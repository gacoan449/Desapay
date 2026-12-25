const reply=(data:unknown,status=410)=>Response.json(data,{status,headers:{"cache-control":"no-store"}});
Deno.serve(async()=>reply({error:"deprecated",message:"Supabase Plugin now uses the per-user supabase-user-connector. This legacy admin-only executor is disabled."},410));
