import 'package:flutter/material.dart';
import '../../ai_engine/theme/sahabat_theme_tokens.dart';
class SahabatApprovalCard extends StatefulWidget {
 const SahabatApprovalCard({super.key,required this.approval,required this.onApprove,required this.onReject});
 final Map<String,dynamic> approval; final Future<void> Function() onApprove,onReject;
 @override State<SahabatApprovalCard> createState()=>_SahabatApprovalCardState();
}
class _SahabatApprovalCardState extends State<SahabatApprovalCard>{
 bool busy=false,details=false;
 static const labels={'create_or_update_file':'Buat atau perbarui file','create_pr':'Buat Pull Request','trigger_workflow':'Jalankan workflow',
 'create_branch':'Buat branch','submit_pr_bundle':'Kirim bundel Pull Request','supabase_read_sql':'Baca data Supabase','supabase_write':'Ubah data Supabase','google_workspace_mutation':'Ubah Google Workspace'};
 Future<void> decide(bool approve)async{if(busy)return;setState(()=>busy=true);try{await(approve?widget.onApprove:widget.onReject)();}finally{if(mounted)setState(()=>busy=false);}}
 @override Widget build(BuildContext context){final t=SahabatThemeTokens.of(context);final type=(widget.approval['action_type']??'').toString();
 final status=(widget.approval['status']??'pending').toString();final risk=(widget.approval['risk_class']??widget.approval['risk_level']??'B').toString().toUpperCase();
 final payload=widget.approval['payload'];final summary=payload is Map?payload.entries.take(3).map((e)=>e.key.toString()+': '+e.value.toString()).join(' · '):'';
 return Container(width:double.infinity,margin:const EdgeInsets.symmetric(vertical:10),padding:const EdgeInsets.all(14),
 decoration:BoxDecoration(color:t.surface,borderRadius:BorderRadius.circular(18),border:Border.all(color:t.border)),
 child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Icon(Icons.verified_user_outlined,color:t.accent),const SizedBox(width:9),
 Expanded(child:Text(labels[type]??'Persetujuan tindakan',style:TextStyle(color:t.ink,fontWeight:FontWeight.w700))),
 Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:4),decoration:BoxDecoration(color:t.warning.withOpacity(.12),borderRadius:BorderRadius.circular(99)),
 child:Text('Risiko '+risk,style:TextStyle(color:t.warning,fontSize:11,fontWeight:FontWeight.w700)))]),
 const SizedBox(height:9),Text(summary.isEmpty?'Tinjau tindakan sebelum melanjutkan.':summary,style:TextStyle(color:t.muted,fontSize:12,height:1.4)),
 TextButton(onPressed:()=>setState(()=>details=!details),child:Text(details?'Sembunyikan detail teknis':'Detail teknis')),
 if(details)ConstrainedBox(constraints:const BoxConstraints(maxHeight:180),child:SingleChildScrollView(child:SelectableText(widget.approval.toString(),style:TextStyle(color:t.muted,fontSize:11)))),
 if(status=='pending'||status=='awaiting_approval')
 Padding(
  padding: const EdgeInsets.only(top: 4),
  child: Row(
   children: [
    Expanded(
     child: OutlinedButton(
      onPressed: busy ? null : () => decide(false),
      style: OutlinedButton.styleFrom(
       minimumSize: const Size(0, 44),
       foregroundColor: t.textPrimary,
       side: BorderSide(color: t.borderHairline),
       shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: const Text('Tolak', maxLines: 1, overflow: TextOverflow.ellipsis),
     ),
    ),
    const SizedBox(width: 10),
    Expanded(
     child: FilledButton(
      onPressed: busy ? null : () => decide(true),
      style: FilledButton.styleFrom(
       minimumSize: const Size(0, 44),
       backgroundColor: t.accent,
       foregroundColor: t.chipActiveText,
       shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Text(
       busy ? 'Memproses...' : 'Setujui',
       maxLines: 1,
       overflow: TextOverflow.ellipsis,
      ),
     ),
    ),
   ],
  ),
 )
 else Text(status=='approved'?'Disetujui • selesai':'Ditolak',style:TextStyle(color:t.muted,fontWeight:FontWeight.w600))
 ]));}
}
