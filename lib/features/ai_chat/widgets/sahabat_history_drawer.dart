import 'package:flutter/material.dart';
class SahabatHistoryDrawer extends StatelessWidget {
 const SahabatHistoryDrawer({super.key,required this.threads,required this.onSelect});
 final List<Map<String,dynamic>> threads;final ValueChanged<Map<String,dynamic>> onSelect;
 String dateLabel(Object? raw){final value=DateTime.tryParse((raw??'').toString());if(value==null)return'Tanggal tidak diketahui';final now=DateTime.now();
 if(DateUtils.isSameDay(value,now))return'Hari ini';if(DateUtils.isSameDay(value,now.subtract(const Duration(days:1))))return'Kemarin';const months = ['Jan','Feb','Mar','Apr','Mei','Jun','Jul','Agu','Sep','Okt','Nov','Des']; return value.day.toString()+' '+months[value.month-1];}
 @override Widget build(BuildContext context)=>Drawer(child:SafeArea(child:ListView(padding:const EdgeInsets.all(14),children:[
 const Text('Riwayat obrolan',style:TextStyle(fontSize:18,fontWeight:FontWeight.w700)),
 for(final thread in threads)ListTile(title:Text((thread['title']??'Obrolan baru').toString(),maxLines:1,overflow:TextOverflow.ellipsis),
 subtitle:Text(dateLabel(thread['updated']??thread['created_at'])),onTap:()=>onSelect(thread))
 ])));
}
