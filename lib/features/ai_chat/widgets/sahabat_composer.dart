import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
class SahabatComposer extends StatelessWidget {
 const SahabatComposer({super.key,required this.controller,required this.sending,required this.enabled,required this.onSend,required this.onStop,required this.onPlus,this.onChanged});
 final TextEditingController controller; final bool sending,enabled; final VoidCallback onSend,onStop,onPlus; final ValueChanged<String>? onChanged;
 @override Widget build(BuildContext context){final dark=Theme.of(context).brightness==Brightness.dark;final accent=Theme.of(context).colorScheme.primary;
 return Container(margin:const EdgeInsets.fromLTRB(12,6,12,8),padding:const EdgeInsets.fromLTRB(8,6,7,6),
 decoration:BoxDecoration(color:dark?const Color(0xFF242826):const Color(0xFFFFFEFC),borderRadius:BorderRadius.circular(28),
 border:Border.all(color:dark?Colors.white.withOpacity(.09):Colors.black.withOpacity(.08))),
 child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
 IconButton(tooltip:'Lampiran dan pengaturan',onPressed:enabled&&!sending?onPlus:null,icon:const Icon(Icons.add_rounded)),
 Expanded(child:TextField(controller:controller,enabled:enabled&&!sending,minLines:1,maxLines:1,onChanged:onChanged,onSubmitted:(_)=>onSend(),
 textCapitalization:TextCapitalization.sentences,decoration:const InputDecoration(hintText:'Tanya Sahabat apa saja...',border:InputBorder.none,isDense:true))),
 const SizedBox(width:6),AnimatedSwitcher(duration:const Duration(milliseconds:200),child:IconButton.filled(key:ValueKey(sending),
 onPressed:sending?onStop:(enabled&&controller.text.trim().isNotEmpty?(){HapticFeedback.selectionClick();onSend();}:null),
 icon:Icon(sending?Icons.stop_rounded:Icons.arrow_upward_rounded),style:IconButton.styleFrom(backgroundColor:sending?const Color(0xFFB94C4C):accent,foregroundColor:Colors.white)))
 ]));}
}
