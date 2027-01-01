import 'package:flutter/material.dart';
import '../../ai_engine/theme/sahabat_theme_tokens.dart';
class SahabatSheets {
 static Future<void> showContext(BuildContext context,{required String tier,required String model,required int contextCount,required int remaining})=>
 showModalBottomSheet<void>(context:context,isScrollControlled:true,backgroundColor:Colors.transparent,builder:(c){
 final t=SahabatThemeTokens.of(c);return SafeArea(child:Container(margin:const EdgeInsets.all(10),padding:const EdgeInsets.all(20),
 decoration:BoxDecoration(color:t.surface,borderRadius:BorderRadius.circular(24),border:Border.all(color:t.border)),
 child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
 Center(child:Container(width:36,height:4,decoration:BoxDecoration(color:t.muted.withOpacity(.4),borderRadius:BorderRadius.circular(9)))),
 const SizedBox(height:18),Text('Mode & penggunaan',style:TextStyle(color:t.ink,fontSize:18,fontWeight:FontWeight.w700)),const SizedBox(height:12),
 for(final entry in {'Paket':tier,'Model':model,'Konteks':contextCount.toString()+' pesan','Sisa harian':remaining.toString()}.entries)
 Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(children:[Expanded(child:Text(entry.key,style:TextStyle(color:t.muted))),
 Text(entry.value,style:TextStyle(color:t.ink,fontWeight:FontWeight.w600))]))
 ])));});
}
