import {
  assertFullOverwriteAllowed, executeRuntimeBatch, executeWithRuntimeRetry,
  resumeCompletedKeys, runtimeIdempotencyKey, shouldStopForRepeat, sliceFileContent, hasCompleteFileReadCoverage,
  loadPagedRows, persistExternalDataTaintStep,
} from "./agent_runtime.ts";
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

Deno.test("read batch runs concurrently and mutation waits for persisted taint", async () => {
  let active = 0, maxActive = 0, taintPersisted = false, mutationSawTaint = false;
  const calls = [
    { name:"read_a", args:{}, risk:"read" as const },
    { name:"read_b", args:{}, risk:"read" as const },
    { name:"write_c", args:{}, risk:"write" as const },
  ];
  const out = await executeRuntimeBatch(calls, [], {
    maxSteps:8,maxTokens:1000,usedTokens:0,startedAt:Date.now(),loopTimeoutMs:5000,toolTimeoutMs:1000,
  }, {
    execute: async (call) => {
      if (call.risk === "read") {
        active++; maxActive=Math.max(maxActive,active);
        await new Promise(r=>setTimeout(r,25)); active--;
        return {ok:true,externalData:call.name==="read_b"};
      }
      mutationSawTaint=taintPersisted; return {ok:true};
    },
    persistStep: async()=>{},
    persistTaint: async()=>{taintPersisted=true;},
  });
  assertEquals(maxActive,2);
  assertEquals(mutationSawTaint,true);
  assertEquals(out.externalDataTainted,true);
});
Deno.test("parallel read resume uses completed checkpoint keys and does not re-run the read", async () => {
  const call={name:"supabase_read_sql",args:{query:"select 1"},risk:"read" as const};
  let executions=0;
  const out=await executeRuntimeBatch([call],[{tool_name:call.name,status:"done",idempotency_key:runtimeIdempotencyKey(call),result:{ok:true,externalData:true}}],{
    maxSteps:8,maxTokens:100,usedTokens:0,startedAt:Date.now(),loopTimeoutMs:1000,toolTimeoutMs:1000,
  },{execute:async()=>{executions++;return {ok:true};},persistStep:async()=>{},persistTaint:async()=>{}});
  assertEquals(executions,0);assertEquals(out.results[0].skipped,true);
});
Deno.test("taint persistence writes a valid done agent_steps row and failure blocks mutation", async () => {
  const rows:Array<Record<string,unknown>>=[];
  const saved=await persistExternalDataTaintStep("run-1",4,async value=>{rows.push(value);return true;});
  assertEquals(saved,true);assertEquals(rows[0]?.tool_name,"external_data_taint");assertEquals(rows[0]?.status,"done");
  let executed=0;
  const call={name:"read",args:{},risk:"read" as const};
  const out=await executeRuntimeBatch([call,{name:"write",args:{},risk:"write"}],[],{
    maxSteps:8,maxTokens:100,usedTokens:0,startedAt:Date.now(),loopTimeoutMs:1000,toolTimeoutMs:1000,
  },{execute:async c=>{if(c.risk==="read")return {ok:true,externalData:true};executed++;return {ok:true};},
    persistStep:async()=>{},persistTaint:async()=>{throw new Error("db unavailable");}});
  assertEquals(executed,0);assertEquals(out.reason,"taint_persist_failed");
});
Deno.test("checkpoint pagination loads multiple pages and fails closed at page cap", async () => {
  const pages=[Array.from({length:2},(_,i)=>i),[2]];
  const loaded=await loadPagedRows(async(from,to)=>({data:pages.shift()||[],error:null}),2,4);
  assertEquals(loaded.complete,true);assertEquals(loaded.rows,[0,1,2]);
  const capped=await loadPagedRows(async()=>({data:[1,2],error:null}),2,1);
  assertEquals(capped.complete,false);
});
Deno.test("resume skips completed idempotency key", async()=>{
  let executions=0;
  const call={name:"write",args:{path:"a",branch:"x"},risk:"write" as const};
  const out=await executeRuntimeBatch([call],[{tool_name:"write",status:"done",idempotency_key:runtimeIdempotencyKey(call)}],{
    maxSteps:8,maxTokens:100,usedTokens:0,startedAt:Date.now(),loopTimeoutMs:1000,toolTimeoutMs:1000,
  },{execute:async()=>{executions++;return {ok:true};},persistStep:async()=>{},persistTaint:async()=>{}});
  assertEquals(executions,0); assertEquals(out.results[0].skipped,true);
  assertEquals(resumeCompletedKeys([{tool_name:"x",status:"done",idempotency_key:"k"}]).has("k"),true);
});
Deno.test("retry only transient allowlisted errors",async()=>{
  let n=0;
  const call={name:"read",args:{},risk:"read" as const,retry:{maxRetries:2,retryOn:["upstream_503"]}};
  const result=await executeWithRuntimeRetry(call,async()=>++n<3?{ok:false,code:"upstream_503",retryable:true}:{ok:true},new AbortController().signal);
  assertEquals(n,3);assertEquals(result.ok,true);
  n=0;
  const permanent=await executeWithRuntimeRetry(call,async()=>{n++;return {ok:false,code:"403",retryable:false};},new AbortController().signal);
  assertEquals(n,1);assertEquals(permanent.ok,false);
});
Deno.test("truncated read blocks full overwrite",()=>{
  assertEquals(assertFullOverwriteAllowed({ok:true,truncated:true}).ok,false);
  assertEquals(assertFullOverwriteAllowed({ok:true,nextOffset:200}).ok,false);
  assertEquals(assertFullOverwriteAllowed({ok:true,truncated:false,nextOffset:null}).ok,true);
});
Deno.test("repeat threshold is deterministic",()=>{
  assertEquals(shouldStopForRepeat(2,3),false);assertEquals(shouldStopForRepeat(3,3),true);
});
Deno.test("abort checkpoints before starting the next mutation",async()=>{
  const abort=new AbortController();abort.abort();
  let executed=0;
  const out=await executeRuntimeBatch([{name:"write",args:{},risk:"write"}],[],{
    maxSteps:8,maxTokens:100,usedTokens:0,startedAt:Date.now(),loopTimeoutMs:1000,toolTimeoutMs:1000,
  },{signal:abort.signal,execute:async()=>{executed++;return {ok:true};},persistStep:async()=>{},persistTaint:async()=>{}});
  assertEquals(executed,0);assertEquals(out.checkpoint,true);assertEquals(out.reason,"cancelled");
});

Deno.test("large file is returned in bounded chunks with explicit resume metadata",()=>{
  const source="x".repeat(50_500);
  const first=sliceFileContent(source,0,40_000);
  assertEquals(first.content.length,40_000);
  assertEquals(first.truncated,true);
  assertEquals(first.total_chars,50_500);
  assertEquals(first.next_offset,40_000);
  const second=sliceFileContent(source,first.next_offset!,40_000);
  assertEquals(second.content.length,10_500);
  assertEquals(second.truncated,false);
  assertEquals(second.next_offset,null);
});

Deno.test("runtime repeat threshold stops at the configured count", async () => {
  let executions = 0;
  const call = { name: "read_same", args: { path: "a" }, risk: "read" as const };
  const out = await executeRuntimeBatch([call, call, call], [], {
    maxSteps: 8, maxTokens: 100, usedTokens: 0, startedAt: Date.now(),
    loopTimeoutMs: 1000, toolTimeoutMs: 1000,
  }, {
    repeatThreshold: 3,
    execute: async () => { executions++; return { ok: true }; },
    persistStep: async () => {},
    persistTaint: async () => {},
  });
  assertEquals(executions, 0);
  assertEquals(out.results.length, 3);
  assertEquals(out.results.every((item) => item.result.code === "loop_repeat_threshold"), true);
});

Deno.test("overwrite requires contiguous coverage of every file range",()=>{
  assertEquals(hasCompleteFileReadCoverage([{offset:0,total_chars:50000,next_offset:40000}]),false);
  assertEquals(hasCompleteFileReadCoverage([
    {offset:0,total_chars:50000,next_offset:40000},
    {offset:40000,total_chars:50000,next_offset:null},
  ]),true);
  assertEquals(hasCompleteFileReadCoverage([{offset:40000,total_chars:50000,next_offset:null}]),false);
  assertEquals(hasCompleteFileReadCoverage([]),false);
});
