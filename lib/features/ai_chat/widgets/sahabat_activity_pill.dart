import 'package:flutter/material.dart';
import '../../ai_engine/theme/sahabat_theme_tokens.dart';
class SahabatActivityPill extends StatefulWidget {
 const SahabatActivityPill({super.key,required this.status,this.summary='',this.steps=const []});
 final String status,summary; final List<Map<String,dynamic>> steps;
 @override State<SahabatActivityPill> createState()=>_SahabatActivityPillState();
}
class _SahabatActivityPillState extends State<SahabatActivityPill>{
 bool expanded=false;
 @override Widget build(BuildContext context){final t=SahabatThemeTokens.of(context);
 return Container(decoration:BoxDecoration(color:t.elevated,borderRadius:BorderRadius.circular(14),border:Border.all(color:t.border)),
 child:Column(children:[InkWell(onTap:()=>setState(()=>expanded=!expanded),child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:9),
 child:Row(children:[Icon(Icons.auto_awesome,size:15,color:t.accent),const SizedBox(width:8),Expanded(child:Text(widget.status.isEmpty?'Menyiapkan jawaban…':widget.status,
 maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:t.muted,fontSize:12))),Icon(expanded?Icons.expand_less:Icons.expand_more,size:17,color:t.muted)]))),
 AnimatedSize(duration:const Duration(milliseconds:220),curve:Curves.easeOutCubic,child:expanded?Padding(padding:const EdgeInsets.fromLTRB(12,0,12,12),
 child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[if(widget.summary.isNotEmpty)Text(widget.summary,style:TextStyle(color:t.muted,fontSize:12)),
 for(final step in widget.steps)Padding(padding:const EdgeInsets.only(top:7),child:Row(children:[Icon(step['status']=='done'?Icons.check_circle:Icons.more_horiz,size:14,color:t.accent),
 const SizedBox(width:7),Expanded(child:Text((step['title']??step['tool']??'Langkah').toString(),style:TextStyle(color:t.ink,fontSize:12)))]))])):const SizedBox.shrink())
 ]));}
}
