import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'sahabat_desapay_service.dart';

class SahabatDesaPayPage extends StatefulWidget {
  final VoidCallback onBackHome;
  const SahabatDesaPayPage({super.key,required this.onBackHome});
  @override State<SahabatDesaPayPage> createState()=>_SahabatDesaPayPageState();
}
class _SahabatDesaPayPageState extends State<SahabatDesaPayPage> {
 final _input=TextEditingController(); final _scroll=ScrollController();
 SahabatQuota? _quota; bool _loading=true,_sending=false,_saveHistory=true,_showHistory=false;
 String _tone='santai'; int _context=6,_generation=0; String? _error;
 List<Map<String,dynamic>> _messages=[]; List<Map<String,dynamic>> _threads=[];
 static const _prompts=['Lagi capek kerja nih','Ide masak hemat hari ini','Cara isi saldo DesaPay','Kasih semangat dong'];
 static const _blue=Color(0xFF1264D8),_navy=Color(0xFF102B59);
 String get _uid=>DateTime.now().microsecondsSinceEpoch.toString();
 @override void initState(){super.initState();_load();}
 @override void dispose(){_input.dispose();_scroll.dispose();super.dispose();}
 Future<void> _load() async {
  try {final prefs=await SharedPreferences.getInstance();final raw=prefs.getString('sahabat_threads_${(await _userKey())}');
   if(raw!=null){final parsed=jsonDecode(raw);if(parsed is List)_threads=parsed.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();}
   _saveHistory=prefs.getBool('sahabat_save_history')??true;
   _tone=prefs.getString('sahabat_tone')??'santai';_context=prefs.getInt('sahabat_context')??6;
   final status=await SahabatDesaPayService.status();
   if(mounted)setState(()=>_quota=status);
  } catch(e){_error=e.toString();}
  if(mounted)setState(()=>_loading=false);
 }
 Future<String> _userKey() async { return 'active_user'; }
 Future<void> _persist() async {
  final p=await SharedPreferences.getInstance();
  await p.setBool('sahabat_save_history',_saveHistory);await p.setString('sahabat_tone',_tone);await p.setInt('sahabat_context',_context);
  if(_saveHistory) await p.setString('sahabat_threads_active',jsonEncode(_threads));
 }
 void _newChat(){if(_messages.isNotEmpty){_archiveThread();}setState(()=>_messages=[]);}
 void _archiveThread(){
  final first=_messages.firstWhere((m)=>m['role']=='user',orElse:()=>{'text':'Obrolan baru'});
  _threads.insert(0,{'id':_uid,'title':(first['text']??'Obrolan baru').toString(),'pinned':false,'messages':_messages,'updatedAt':DateTime.now().toIso8601String()});
  if(_threads.length>40)_threads.removeLast();_persist();
 }
 Future<void> _send([String? prompt]) async {
  final message=(prompt??_input.text).trim();if(message.isEmpty||_sending)return;
  if((_quota?.remaining??1)<=0){_toast('Kuota ngobrol gratis hari ini sudah habis nih.');return;}
  final generation=++_generation;
  setState((){_sending=true;_error=null;_messages.add({'role':'user','text':message});_input.clear();});
  _jumpBottom();
  try{
   final history=_messages.where((m)=>m['role']=='user'||m['role']=='model').toList();
   final trimmed=history.length>_context?history.sublist(history.length-_context):history;
   final reply=await SahabatDesaPayService.send(message:message,history:trimmed.take(trimmed.length-1).map((m)=>{'role':m['role'] as String,'text':m['text'] as String}).toList(),contextLimit:_context,tone:_tone);
   if(!mounted||generation!=_generation)return;
   setState(()=>_messages.add({'role':'model','text':reply.text,'actionLabel':reply.actionLabel,'actionTarget':reply.actionTarget}));
   await _refreshQuota();
  }catch(e){if(mounted&&generation==_generation)setState(()=>_error=e.toString());}
  finally{if(mounted&&generation==_generation)setState(()=>_sending=false);_jumpBottom();}
 }
 Future<void> _refreshQuota() async {try{final q=await SahabatDesaPayService.status();if(mounted)setState(()=>_quota=q);}catch(_){}}
 void _stop(){_generation++;setState(()=>_sending=false);}
 void _jumpBottom()=>WidgetsBinding.instance.addPostFrameCallback((_) {if(_scroll.hasClients)_scroll.animateTo(_scroll.position.maxScrollExtent,duration:const Duration(milliseconds:260),curve:Curves.easeOut);});
 void _toast(String s)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));
 void _openAction(String? target){
  if(target==null)return;
  if(target=='wallet'||target=='ppob'){widget.onBackHome();_toast(target=='wallet'?'Buka Dompet dari menu Beranda.':'Pilih layanan PPOB di Beranda.');}
  else if(target=='belanjaku'){widget.onBackHome();_toast('Belanjaku tersedia dari menu Beranda.');}
  else if(target=='cs'){widget.onBackHome();_toast('Hubungi CS melalui tombol bantuan di Beranda.');}
 }
 Future<void> _settings() async {
  await showModalBottomSheet(context:context,isScrollControlled:true,backgroundColor:Colors.transparent,builder:(ctx)=>StatefulBuilder(builder:(ctx,setSheet)=>Container(
   padding:const EdgeInsets.fromLTRB(22,14,22,30),decoration:const BoxDecoration(color:Colors.white,borderRadius:BorderRadius.vertical(top:Radius.circular(28))),
   child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
    Center(child:Container(width:42,height:5,decoration:BoxDecoration(color:Colors.black12,borderRadius:BorderRadius.circular(8)))),
    const SizedBox(height:20),const Text('Pengaturan Ngobrol & Hemat Token',style:TextStyle(fontSize:20,fontWeight:FontWeight.w800)),
    const SizedBox(height:6),const Text('Atur gaya bahasa dan panjang ingatan agar kuota tetap awet.',style:TextStyle(color:Colors.blueGrey)),
    const SizedBox(height:18),const Text('Gaya bahasa',style:TextStyle(fontWeight:FontWeight.w700)),
    const SizedBox(height:10),Row(children:['santai','seimbang','solutif'].map((t)=>Expanded(child:Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(label:Text(t[0].toUpperCase()+t.substring(1)),selected:_tone==t,onSelected:(_){setSheet(()=>_tone=t);setState((){});} )))).toList()),
    const SizedBox(height:18),const Text('Panjang konteks (maks. admin)',style:TextStyle(fontWeight:FontWeight.w700)),
    ...[4,6,10].map((v)=>ListTile(contentPadding:EdgeInsets.zero,title:Text(v==4?'Hemat':'${v==6?'Standar':'Panjang'}'),subtitle:Text('$v pesan · ${v==4?'kuota paling irit':v==6?'pas untuk ngobrol':'konteks lebih utuh'}'),trailing:Text(_context==v?'Dipilih':v>(_quota?.contextMessages??6)?'Dibatasi admin':'Pilih',style:TextStyle(color:v>(_quota?.contextMessages??6)?Colors.black26:_blue,fontWeight:FontWeight.w700)),onTap:v>(_quota?.contextMessages??6)?null:()=>setSheet(()=>_context=v))),
    SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Simpan riwayat obrolan',style:TextStyle(fontWeight:FontWeight.w700)),subtitle:const Text('Matikan untuk obrolan sementara yang tidak disimpan di perangkat.'),value:_saveHistory,onChanged:(v)=>setSheet(()=>_saveHistory=v)),
    SizedBox(width:double.infinity,child:FilledButton(onPressed:()async{await _persist();if(ctx.mounted)Navigator.pop(ctx);},child:const Text('Simpan pengaturan'))),
   ]))));
 }
 Future<void> _history() async {
  final search=TextEditingController();
  await showModalBottomSheet(context:context,isScrollControlled:true,backgroundColor:Colors.transparent,builder:(ctx)=>StatefulBuilder(builder:(ctx,setSheet){
   final filtered=_threads.where((t)=>(t['title']??'').toString().toLowerCase().contains(search.text.toLowerCase())).toList()..sort((a,b)=>(b['pinned']==true?1:0).compareTo(a['pinned']==true?1:0));
   return Container(height:MediaQuery.sizeOf(ctx).height*.78,padding:const EdgeInsets.all(20),decoration:const BoxDecoration(color:Colors.white,borderRadius:BorderRadius.vertical(top:Radius.circular(26))),child:Column(children:[
    const Text('Riwayat Obrolan',style:TextStyle(fontSize:20,fontWeight:FontWeight.w800)),const SizedBox(height:12),
    TextField(controller:search,decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Cari obrolan...',border:OutlineInputBorder()),onChanged:(_)=>setSheet(()=>{})),
    const SizedBox(height:10),Expanded(child:filtered.isEmpty?const Center(child:Text('Belum ada obrolan tersimpan.')):ListView(children:filtered.map((t)=>ListTile(leading:Icon(t['pinned']==true?Icons.push_pin:Icons.chat_bubble_outline,color:_blue),title:Text((t['title']??'Obrolan').toString(),maxLines:1,overflow:TextOverflow.ellipsis),onTap:(){setState(()=>_messages=List<Map<String,dynamic>>.from(t['messages']??[]));Navigator.pop(ctx);},trailing:PopupMenuButton<String>(onSelected:(v){if(v=='pin')t['pinned']=!(t['pinned']==true);if(v=='delete')_threads.remove(t);_persist();setSheet(()=>{});},itemBuilder:(_)=>[PopupMenuItem(value:'pin',child:Text(t['pinned']==true?'Lepas pin':'Sematkan')),const PopupMenuItem(value:'delete',child:Text('Hapus'))]))).toList())),
   ]));
  }));
  search.dispose();
 }
 @override Widget build(BuildContext context){
  final remaining=_quota?.remaining??0,limit=_quota?.dailyLimit??20;
  return Scaffold(backgroundColor:const Color(0xFFF3F7FD),appBar:AppBar(backgroundColor:Colors.white,elevation:0,leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:widget.onBackHome),title:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Sahabat DesaPay',style:TextStyle(fontSize:17,fontWeight:FontWeight.w800)),Text('${_quota==null?'Memuat kuota...':'$remaining/$limit chat tersisa · Konteks ${_quota!.contextMessages}'}',style:const TextStyle(fontSize:11,color:Colors.blueGrey))]),actions:[IconButton(tooltip:'Riwayat Obrolan',onPressed:_history,icon:const Icon(Icons.history)),IconButton(tooltip:'Pengaturan Hemat Token',onPressed:_settings,icon:const Icon(Icons.tune)),IconButton(tooltip:'Obrolan Baru',onPressed:_newChat,icon:const Icon(Icons.add,color:_blue))]),
  body:_loading?const Center(child:CircularProgressIndicator()):Column(children:[
   if(_quota!=null)Padding(padding:const EdgeInsets.fromLTRB(18,12,18,0),child:ClipRRect(borderRadius:BorderRadius.circular(20),child:LinearProgressIndicator(value:limit==0?0:remaining/limit,minHeight:6,backgroundColor:Colors.blue.shade100,color:_blue))),
   if(_quota?.enabled==false) _notice(_quota?.maintenanceMessage??'Sahabat DesaPay sedang perawatan.'),
   if(_quota!=null&&remaining==0) _notice('Kuota ngobrol gratis hari ini sudah habis nih. Yuk transaksi atau balik lagi besok ya!'),
   Expanded(child:_messages.isEmpty?_empty():ListView.builder(controller:_scroll,padding:const EdgeInsets.fromLTRB(18,18,18,12),itemCount:_messages.length+( _sending?1:0),itemBuilder:(ctx,i){if(i==_messages.length)return const _Typing();final m=_messages[i];final user=m['role']=='user';return Align(alignment:user?Alignment.centerRight:Alignment.centerLeft,child:Container(margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(14),constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(context).width*.82),decoration:BoxDecoration(color:user?_blue:Colors.white,borderRadius:BorderRadius.circular(20),boxShadow:[BoxShadow(color:Colors.black.withOpacity(.04),blurRadius:12)]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(m['text']??'',style:TextStyle(color:user?Colors.white:const Color(0xFF18283E),height:1.45)),if(!user)...[const SizedBox(height:8),Wrap(spacing:6,children:[IconButton(visualDensity:VisualDensity.compact,tooltip:'Salin',onPressed:()=>Clipboard.setData(ClipboardData(text:m['text']??'')),icon:const Icon(Icons.copy,size:17)),IconButton(visualDensity:VisualDensity.compact,tooltip:'Suka',onPressed:()=>_toast('Terima kasih atas penilaiannya!'),icon:const Icon(Icons.thumb_up_alt_outlined,size:17)),IconButton(visualDensity:VisualDensity.compact,tooltip:'Kurang pas',onPressed:()=>_toast('Masukan diterima.'),icon:const Icon(Icons.thumb_down_alt_outlined,size:17)),IconButton(visualDensity:VisualDensity.compact,tooltip:'Ulangi',onPressed:()=>_send(_messages.where((x)=>x['role']=='user').last['text'] as String),icon:const Icon(Icons.refresh,size:17))]),if(m['actionTarget']!=null)TextButton.icon(onPressed:()=>_openAction(m['actionTarget'] as String),icon:const Icon(Icons.open_in_new),label:Text(m['actionLabel']??'Buka'))]]))));})),
   if(_error!=null)Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:Text(_error!,style:const TextStyle(color:Colors.red,fontSize:12))),
   _composer(remaining),
  ]));
 }
 Widget _empty()=>ListView(padding:const EdgeInsets.fromLTRB(18,22,18,16),children:[
  Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(gradient:const LinearGradient(colors:[_blue,Color(0xFF0BA5E9)],begin:Alignment.topLeft,end:Alignment.bottomRight),borderRadius:BorderRadius.circular(26),boxShadow:[BoxShadow(color:_blue.withOpacity(.18),blurRadius:22,offset:const Offset(0,10))]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Icon(Icons.auto_awesome,color:Colors.white,size:30),const SizedBox(height:12),const Text('Hai, Sahabat DesaPay!',style:TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.w800)),const SizedBox(height:6),const Text('Mau cerita, cari ide, atau butuh bantuan hari ini? Aku siap menemani.',style:TextStyle(color:Colors.white,height:1.4)),const SizedBox(height:16),const Divider(color:Colors.white38),Text('${_quota?.remaining??0}/${_quota?.dailyLimit??20} chat gratis tersisa hari ini',style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700))]),
  const Padding(padding:EdgeInsets.fromLTRB(4,26,4,12),child:Text('Mulai cepat',style:TextStyle(fontSize:16,fontWeight:FontWeight.w800))),
  GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,crossAxisSpacing:12,mainAxisSpacing:12,childAspectRatio:1.35,children:_prompts.map((p)=>Material(color:Colors.white,borderRadius:BorderRadius.circular(20),child:InkWell(borderRadius:BorderRadius.circular(20),onTap:()=>_send(p),child:Padding(padding:const EdgeInsets.all(16),child:Align(alignment:Alignment.centerLeft,child:Text(p,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:15))))))).toList()),
 ]);
 Widget _composer(int remaining)=>SafeArea(top:false,child:Container(padding:const EdgeInsets.fromLTRB(14,10,14,12),decoration:BoxDecoration(color:Colors.white,boxShadow:[BoxShadow(color:Colors.black.withOpacity(.05),blurRadius:16,offset:const Offset(0,-4))]),child:Column(children:[Row(children:[Text('Mode ${_tone[0].toUpperCase()+_tone.substring(1)} · Konteks $_context pesan',style:const TextStyle(color:Colors.blueGrey,fontSize:11)),const Spacer(),Text('${_input.text.length}/600',style:const TextStyle(color:Colors.blueGrey,fontSize:11))]),const SizedBox(height:8),Row(children:[Expanded(child:TextField(controller:_input,maxLength:600,minLines:1,maxLines:4,onChanged:(_)=>setState((){}),onSubmitted:(_)=>_send(),decoration:InputDecoration(counterText:'',hintText:'Tulis cerita atau pertanyaanmu...',filled:true,fillColor:const Color(0xFFF5F8FC),border:OutlineInputBorder(borderRadius:BorderRadius.circular(28),borderSide:BorderSide.none),contentPadding:const EdgeInsets.symmetric(horizontal:18,vertical:14)))),const SizedBox(width:8),CircleAvatar(radius:25,backgroundColor:_sending?Colors.orange:_blue,child:IconButton(onPressed:_sending?_stop:remaining<=0?null:()=>_send(),icon:Icon(_sending?Icons.stop_rounded:Icons.arrow_upward_rounded,color:Colors.white)))] )])));
 Widget _notice(String text)=>Container(width:double.infinity,margin:const EdgeInsets.fromLTRB(16,10,16,0),padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:const Color(0xFFEAF3FF),borderRadius:BorderRadius.circular(16)),child:Text(text,style:const TextStyle(color:_navy,fontSize:13)));
}
class _Typing extends StatelessWidget {const _Typing();@override Widget build(BuildContext context)=>const Align(alignment:Alignment.centerLeft,child:Padding(padding:EdgeInsets.only(bottom:14),child:Text('Sahabat sedang mengetik…',style:TextStyle(color:Colors.blueGrey,fontStyle:FontStyle.italic))));}
