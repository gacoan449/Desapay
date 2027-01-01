import 'package:flutter/material.dart';
class SahabatWidgetRegistry {
 const SahabatWidgetRegistry();
 static const supported={'status_badge','key_value','action_summary'};
 Widget build(BuildContext context,Map<String,dynamic> spec){final type=(spec['type']??'').toString();final label=(spec['label']??'Konten interaktif').toString();final value=(spec['value']??'').toString();
 switch(type){case 'status_badge':return Chip(label:Text(label),avatar:const Icon(Icons.info_outline,size:16));
 case 'key_value':return ListTile(dense:true,title:Text(label),subtitle:Text(value));
 case 'action_summary':return ListTile(dense:true,leading:const Icon(Icons.task_alt_outlined),title:Text(label),subtitle:Text(value));
 default:return Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(12)),child:Text('Konten belum didukung: '+label));}}
}
