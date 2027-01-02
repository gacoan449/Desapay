import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../ai_engine/theme/sahabat_theme_tokens.dart';

class SahabatSourceEntry {
  const SahabatSourceEntry({required this.uri,required this.domain,required this.title});
  final Uri uri; final String domain; final String title;
}
List<SahabatSourceEntry> normalizeSahabatSources(Iterable<Map<String,dynamic>> sources){
  final seen=<String>{};final out=<SahabatSourceEntry>[];
  for(final src in sources){
    final raw=(src['url']??src['href']??src['link']??'').toString().trim();
    final uri=Uri.tryParse(raw);
    if(uri==null||!const ['http','https'].contains(uri.scheme.toLowerCase())||uri.host.isEmpty)continue;
    final host=uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'),'');
    if(!seen.add(host))continue;
    final title=(src['title']??src['name']??host).toString().trim();
    out.add(SahabatSourceEntry(uri:uri,domain:host,title:title.isEmpty?host:title));
  }
  return List.unmodifiable(out);
}
class SahabatSourcePills extends StatelessWidget{
  const SahabatSourcePills({super.key,required this.sources,this.onOpen,this.showFavicons=true});
  final List<Map<String,dynamic>> sources;final Future<void> Function(Uri)? onOpen;final bool showFavicons;
  @override Widget build(BuildContext context){
    final t=SahabatThemeTokens.of(context);final entries=normalizeSahabatSources(sources);
    if(entries.isEmpty)return const SizedBox.shrink();
    return Wrap(spacing:7,runSpacing:7,children:[
      for(final e in entries.take(3))_pill(e,t),
      if(entries.length>3)Material(color:t.surfaceElevated,shape:const StadiumBorder(),child:InkWell(
        borderRadius:BorderRadius.circular(999),onTap:()=>_showAll(context,entries,t),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:7),
          child:Text('+${entries.length-3}',style:TextStyle(color:t.textPrimary,fontSize:11.5,fontWeight:FontWeight.w600))))),
    ]);
  }
  Widget _pill(SahabatSourceEntry e,SahabatThemeTokens t)=>Material(color:t.surface,shape:const StadiumBorder(),child:InkWell(
    borderRadius:BorderRadius.circular(999),onTap:()=>_open(e.uri),
    child:Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:6),
      decoration:BoxDecoration(border:Border.all(color:t.borderHairline),borderRadius:BorderRadius.circular(999)),
      child:Row(mainAxisSize:MainAxisSize.min,children:[
        ClipOval(child:SizedBox(width:16,height:16,child:showFavicons
          ?Image.network('https://www.google.com/s2/favicons?domain=${e.domain}&sz=64',width:16,height:16,fit:BoxFit.cover,
             frameBuilder:(c,ch,fr,sync)=>fr==null?_fallback(e,t):ch,errorBuilder:(c,x,st)=>_fallback(e,t))
          :_fallback(e,t))),
        const SizedBox(width:6),Text(e.domain,maxLines:1,overflow:TextOverflow.ellipsis,
          style:TextStyle(color:t.textPrimary,fontSize:11.5,fontWeight:FontWeight.w500)),
      ]))));
  Widget _fallback(SahabatSourceEntry e,SahabatThemeTokens t){
    final initial=e.domain.isEmpty?'':e.domain.substring(0,1).toUpperCase();
    return CircleAvatar(radius:8,backgroundColor:t.accentSoft,child:initial.isEmpty?Icon(Icons.public,size:10,color:t.accent):
      Text(initial,style:TextStyle(color:t.accent,fontSize:8,fontWeight:FontWeight.w700)));
  }
  Future<void> _showAll(BuildContext c,List<SahabatSourceEntry> entries,SahabatThemeTokens t)=>showModalBottomSheet<void>(
    context:c,backgroundColor:t.surface,elevation:0,isScrollControlled:true,
    shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(24))),
    builder:(sheet)=>SafeArea(child:Padding(padding:const EdgeInsets.fromLTRB(16,16,16,12),
      child:ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(sheet).height*.72),
        child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Center(child:Container(width:36,height:4,decoration:BoxDecoration(color:t.textSecondary.withOpacity(.35),borderRadius:BorderRadius.circular(99)))),
          const SizedBox(height:16),Text('Semua sumber',style:TextStyle(color:t.textPrimary,fontSize:17,fontWeight:FontWeight.w700)),
          const SizedBox(height:8),Flexible(child:ListView.separated(shrinkWrap:true,itemCount:entries.length,
            separatorBuilder:(_,__)=>Divider(height:1,color:t.borderHairline),itemBuilder:(ctx,i){final e=entries[i];return ListTile(
              contentPadding:EdgeInsets.zero,leading:ClipOval(child:SizedBox(width:24,height:24,child:showFavicons
                ?Image.network('https://www.google.com/s2/favicons?domain=${e.domain}&sz=64',width:24,height:24,fit:BoxFit.cover,errorBuilder:(c,x,st)=>_fallback(e,t))
                :_fallback(e,t))),
              title:Text(e.title,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(color:t.textPrimary,fontSize:13,fontWeight:FontWeight.w600)),
              subtitle:Text(e.domain,style:TextStyle(color:t.textSecondary,fontSize:11.5)),
              onTap:(){Navigator.of(sheet).pop();_open(e.uri);},
            );})),
        ])))));
  void _open(Uri uri){final cb=onOpen;if(cb!=null){unawaited(cb(uri));return;}
    unawaited(launchUrl(uri,mode:LaunchMode.externalApplication).then<void>((_){}));}
}
