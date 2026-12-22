import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'package:http/http.dart' as http;
import '../../services/hybrid_backend_service.dart';
import '../home/models/home_banner.dart';
import '../home/repositories/home_banner_repository.dart';
import 'widgets/slim_chat_promo_strip.dart';

const _blue = Color(0xFF125BC3);
const _sky = Color(0xFF08A7E8);
const _ink = Color(0xFF17243A);
const _muted = Color(0xFF7C899A);
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

class SahabatDesaPayPage extends StatefulWidget {
  const SahabatDesaPayPage({super.key});
  @override
  State<SahabatDesaPayPage> createState() => _SahabatDesaPayPageState();
}
class _SahabatDesaPayPageState extends State<SahabatDesaPayPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final HomeBannerRepository _bannerRepository = HomeBannerRepository();
  late final Stream<List<HomeBanner>> _chatBanners;
  final List<Map<String,dynamic>> _messages=[];
  List<Map<String,dynamic>> _threads=[];
  bool _sending=false,_saveHistory=true;
  bool _enabled=true;
  int _remaining=20,_dailyLimit=20,_context=6;
  String _tone='santai',_maintenance='';
  Completer<void>? _activeAbort;
  int _requestGeneration=0;
  @override void initState(){super.initState();_chatBanners=_bannerRepository.watchBanners(includeDefaults:false,placement:'chat_ai');_loadLocal();_refresh();}
  @override void dispose(){_requestGeneration++;final abort=_activeAbort;if(abort!=null&&!abort.isCompleted)abort.complete();_activeAbort=null;_input.dispose();_scroll.dispose();super.dispose();}
  String get _uid=>FirebaseAuth.instance.currentUser?.uid??'guest';
  String get _storageKey=>'sahabat_threads_$_uid';
  Future<void> _loadLocal() async {final p=await SharedPreferences.getInstance();final raw=p.getString(_storageKey);if(raw!=null){try{_threads=(jsonDecode(raw) as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();}catch(_){}} if(mounted)setState((){});}
  Future<void> _persist() async {if(!_saveHistory)return;final p=await SharedPreferences.getInstance();await p.setString(_storageKey,jsonEncode(_threads));}
  Future<Map<String,dynamic>> _invoke(String method,{Map<String,dynamic>? body,Completer<void>? abort}) async {
    if(!HybridBackendService.isConfigured) throw StateError('Backend Supabase belum dikonfigurasi pada APK.');
    await HybridBackendService.initialize();
    final user=FirebaseAuth.instance.currentUser;if(user==null)throw StateError('Silakan login kembali.');
    final token=await user.getIdToken();if(token==null)throw StateError('Sesi login tidak tersedia.');
    final uri=Uri.parse('$_supabaseUrl/functions/v1/sahabat-desapay');
    final http.BaseRequest request=abort==null
      ?http.Request(method,uri)
      :http.AbortableRequest(method,uri,abortTrigger:abort.future);
    request.headers.addAll({'apikey':_supabaseKey,'Authorization':'Bearer $token','Content-Type':'application/json'});
    if(body!=null && request is http.Request)request.body=jsonEncode(body);
    final client=http.Client();
    try{
      final streamed=await client.send(request);
      final res=await http.Response.fromStream(streamed);
      final decoded=jsonDecode(res.body);
      if(decoded is! Map)throw StateError('Respons Sahabat tidak valid.');
      final data=Map<String,dynamic>.from(decoded);
      if(res.statusCode<200||res.statusCode>=300){if(res.statusCode==429)data['_status']=429;throw _ChatException(data);}
      return data;
    }finally{client.close();}
  }
  Future<void> _refresh() async {try{final d=await _invoke('GET');if(mounted)setState(()=>_applyStatus(d));}catch(e){if(mounted)setState(()=>_maintenance=e.toString());}}
  void _applyStatus(Map<String,dynamic> d){_enabled=d['enabled']==true;_dailyLimit=(d['dailyLimit'] as num?)?.toInt()??20;_remaining=(d['remaining'] as num?)?.toInt()??20;_context=(d['maxContextMessages'] as num?)?.toInt()??6;_maintenance=(d['maintenanceMessage']??'').toString();}
  Future<void> _send([String? starter]) async {
    final message=(starter??_input.text).trim();if(message.isEmpty||_sending||_remaining<=0||!_enabled)return;
    if(message.length>600){_snack('Maksimal 600 karakter ya.');return;}
    final generation=++_requestGeneration;
    final abort=Completer<void>();_activeAbort=abort;
    _input.clear();setState(()=>_sending=true);
    final userMsg={'role':'user','text':message,'time':DateTime.now().toIso8601String()};
    setState(()=>_messages.add(userMsg));_toBottom();
    try{
      final history=_messages.length>1?_messages.sublist(0,_messages.length-1).take(_context).map((m)=>{'role':m['role']=='ai'?'model':'user','text':m['text']}).toList():<Map<String,String>>[];
      final d=await _invoke('POST',body:{'message':message,'history':history,'contextLimit':_context,'tone':_tone},abort:abort);
      if(generation!=_requestGeneration)return;
      setState(()=>_remaining=(d['remaining'] as num?)?.toInt()??(_remaining-1));
      _messages.add({'role':'ai','text':d['reply']??'Maaf, belum ada jawaban.','action':d['action']});
      await _saveThread();_toBottom();
    } on _ChatException catch(e){if(generation!=_requestGeneration)return;if(e.status==429)setState(()=>_remaining=0);_messages.add({'role':'ai','text':e.data['message']??'Kuota ngobrol gratis hari ini sudah habis nih. Yuk transaksi atau balik lagi besok ya!'});await _saveThread();}
    catch(e){if(generation==_requestGeneration){_messages.add({'role':'ai','text':'Maaf, Sahabat belum bisa tersambung. Periksa koneksi lalu coba lagi ya.'});_snack(e.toString());}}
    finally{if(generation==_requestGeneration){_activeAbort=null;if(mounted)setState(()=>_sending=false);}}
  }
  Future<void> _saveThread() async {if(_messages.isEmpty)return;final id=DateTime.now().millisecondsSinceEpoch.toString();final old=_threads.indexWhere((t)=>t['active']==true);final thread={'id':id,'title':(_messages.first['text']??'Obrolan baru').toString(),'messages':_messages.map((m)=>Map<String,dynamic>.from(m)).toList(),'updated':DateTime.now().toIso8601String(),'pinned':false,'active':true};if(old>=0)_threads.removeAt(old);_threads.insert(0,thread);await _persist();}
  void _newChat(){for(final thread in _threads){thread['active']=false;}setState(()=>_messages.clear());_persist();}
  void _stop(){if(!_sending)return;_requestGeneration++;final abort=_activeAbort;_activeAbort=null;if(abort!=null&&!abort.isCompleted)abort.complete();setState(()=>_sending=false);_messages.add({'role':'ai','text':'Balasan dihentikan.'});_saveThread();_toBottom();}
  void _repeatLast(){final previous=_messages.where((x)=>x['role']=='user').toList();if(previous.isNotEmpty)_send(previous.last['text']?.toString());}
  void _toBottom(){WidgetsBinding.instance.addPostFrameCallback((_){if(_scroll.hasClients)_scroll.animateTo(_scroll.position.maxScrollExtent,duration:const Duration(milliseconds:250),curve:Curves.easeOut);});}
  void _snack(String s)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));
  Future<void> _settings() async {String tone=_tone;int ctx=_context;bool save=_saveHistory;await showModalBottomSheet<void>(context:context,isScrollControlled:true,useSafeArea:true,shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(28))),builder:(c)=>SafeArea(top:false,child:StatefulBuilder(builder:(c,set)=>Padding(padding:EdgeInsets.fromLTRB(22,20,22,MediaQuery.viewInsetsOf(c).bottom+20),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Center(child:Text('Pengaturan Ngobrol & Hemat Token',style:TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:_ink))),
    const SizedBox(height:8),const Text('Atur panjang ingatan dan gaya bahasa agar kuota tetap awet.',style:TextStyle(color:_muted)),
    const SizedBox(height:22),const Text('Gaya bahasa',style:TextStyle(fontWeight:FontWeight.w700)),
    const SizedBox(height:8),Wrap(spacing:8,children:[for(final t in ['santai','seimbang','solutif'])ChoiceChip(label:Text(t[0].toUpperCase()+t.substring(1)),selected:tone==t,onSelected:(_)=>set(()=>tone=t))]),
    const SizedBox(height:18),const Text('Panjang konteks',style:TextStyle(fontWeight:FontWeight.w700)),
    for(final n in [4,6,10])RadioListTile<int>(contentPadding:EdgeInsets.zero,value:n,groupValue:ctx,title:Text(n==4?'Hemat · 4 pesan':n==6?'Standar · 6 pesan':'Panjang · 10 pesan'),subtitle:n>_context?Text('Dibatasi admin (maks. $_context)',style:const TextStyle(color:_muted)):null,onChanged:n>_context?null:(v)=>set(()=>ctx=v??ctx)),
    SwitchListTile(contentPadding:EdgeInsets.zero,value:save,title:const Text('Simpan riwayat obrolan'),subtitle:const Text('Riwayat tersimpan lokal pada perangkat ini.'),onChanged:(v)=>set(()=>save=v)),
    SizedBox(width:double.infinity,child:FilledButton(onPressed:(){setState((){_tone=tone;_context=ctx;_saveHistory=save;});Navigator.pop(c);},child:const Text('Simpan pengaturan'))),
  ])))));}
  Future<void> _history() async {
    final search = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            18, 18, 18, MediaQuery.viewInsetsOf(sheetContext).bottom + 20,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .65,
            child: Column(
              children: [
                const Text('Riwayat Obrolan',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                TextField(
                  controller: search,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Cari obrolan...',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => refreshSheet(() {}),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView(
                    children: [
                      for (final thread in _threads.where((item) =>
                        (item['title'] ?? '').toString().toLowerCase()
                          .contains(search.text.toLowerCase())))
                        ListTile(
                          leading: Icon(
                            thread['pinned'] == true
                              ? Icons.push_pin : Icons.chat_bubble_outline,
                            color: _blue,
                          ),
                          title: Text((thread['title'] ?? 'Obrolan').toString()),
                          subtitle: Text((thread['updated'] ?? '').toString(),
                            maxLines: 1),
                          onTap: () {
                            setState(() {
                              for (final item in _threads) {
                                item['active'] = false;
                              }
                              thread['active'] = true;
                              _messages
                                ..clear()
                                ..addAll((thread['messages'] as List? ?? [])
                                  .whereType<Map>()
                                  .map((item) => Map<String, dynamic>.from(item)));
                            });
                            _persist();
                            Navigator.pop(sheetContext);
                            _toBottom();
                          },
                          trailing: PopupMenuButton<String>(
                            onSelected: (value) async {
                              if (value == 'pin') {
                                thread['pinned'] = thread['pinned'] != true;
                              } else if (value == 'delete') {
                                _threads.remove(thread);
                              }
                              await _persist();
                              refreshSheet(() {});
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'pin',
                                child: Text('Pin / Lepas pin')),
                              PopupMenuItem(value: 'delete',
                                child: Text('Hapus')),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    search.dispose();
  }
  void _action(String target){Navigator.pop(context,target);}
  @override Widget build(BuildContext context){return AnnotatedRegion<SystemUiOverlayStyle>(value:SystemUiOverlayStyle.dark.copyWith(statusBarColor:Colors.white,statusBarIconBrightness:Brightness.dark,statusBarBrightness:Brightness.light),child:Scaffold(backgroundColor:Colors.white,body:SafeArea(child:Column(children:[
    Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(12,8,12,12),child:Row(children:[
      IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.arrow_back,color:_ink)),const CircleAvatar(backgroundColor:_blue,child:Icon(Icons.auto_awesome,color:Colors.white)),const SizedBox(width:10),
      const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Sahabat DesaPay',style:TextStyle(fontSize:17,fontWeight:FontWeight.w800,color:_ink)),Text('Teman ngobrol & asisten harian',style:TextStyle(fontSize:11,color:_muted))])),
      IconButton(tooltip:'Riwayat Obrolan',onPressed:_history,icon:const Icon(Icons.history,color:_blue)),IconButton(tooltip:'Pengaturan Hemat Token',onPressed:_settings,icon:const Icon(Icons.tune,color:_blue)),IconButton(tooltip:'Obrolan Baru',onPressed:_newChat,icon:const Icon(Icons.add,color:_blue)),
    ])),
    Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(18,0,18,14),child:Row(children:[Expanded(child:Text(' $_remaining/$_dailyLimit chat tersisa · Konteks $_context',style:const TextStyle(color:_muted,fontSize:12))),Text('${_remaining} tersisa',style:const TextStyle(color:_blue,fontWeight:FontWeight.w700,fontSize:12))])),
    Expanded(child:_messages.isEmpty?_empty():ListView.builder(controller:_scroll,padding:const EdgeInsets.all(16),itemCount:_messages.length+( _sending?1:0),itemBuilder:(c,i){if(i==_messages.length)return const Align(alignment:Alignment.centerLeft,child:Padding(padding:EdgeInsets.all(12),child:Text('Sahabat sedang mengetik…',style:TextStyle(color:_muted,fontStyle:FontStyle.italic))));final m=_messages[i];final ai=m['role']=='ai';final action=m['action'];return Align(alignment:ai?Alignment.centerLeft:Alignment.centerRight,child:Container(margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(14),constraints:const BoxConstraints(maxWidth:310),decoration:BoxDecoration(color:ai?Colors.white:_blue,borderRadius:BorderRadius.circular(20),boxShadow:[BoxShadow(color:Colors.black.withOpacity(.04),blurRadius:12)]),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(m['text']??'',style:TextStyle(color:ai?_ink:Colors.white,height:1.4)),if(ai&&action is Map&&action['target']!=null)Padding(padding:const EdgeInsets.only(top:10),child:OutlinedButton(onPressed:()=>_action(action['target'].toString()),child:Text(action['label']??'Buka layanan'))),if(ai)Row(mainAxisSize:MainAxisSize.min,children:[IconButton(onPressed:()=>Clipboard.setData(ClipboardData(text:m['text']??'')),icon:const Icon(Icons.copy,size:17)),IconButton(onPressed:()=>_snack('Terima kasih atas penilaianmu.'),icon:const Icon(Icons.thumb_up_alt_outlined,size:17)),IconButton(onPressed:()=>_snack('Masukan diterima.'),icon:const Icon(Icons.thumb_down_alt_outlined,size:17)),IconButton(onPressed:()=>_repeatLast(),icon:const Icon(Icons.refresh,size:17))])]))); })),
    if(!_enabled||_remaining<=0)Container(margin:const EdgeInsets.all(14),padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(16)),child:Text(!_enabled?(_maintenance.isEmpty?'Sahabat sedang dalam perawatan.':_maintenance):'Kuota ngobrol gratis hari ini sudah habis nih. Yuk transaksi atau balik lagi besok ya!',style:const TextStyle(color:_muted))),
    SlimChatPromoStrip(banners:_chatBanners),
    Container(padding:const EdgeInsets.fromLTRB(14,8,14,14),color:const Color(0xFFF4F7FD),child:Column(children:[Padding(padding:const EdgeInsets.fromLTRB(8,0,8,7),child:Row(children:[Expanded(child:Text('Mode ${_tone[0].toUpperCase()}${_tone.substring(1)} · $_context pesan konteks · ${_input.text.length}/600',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted,fontSize:11)))])),Row(children:[Expanded(child:TextField(controller:_input,maxLength:600,minLines:1,maxLines:4,enabled:_enabled&&_remaining>0&&!_sending,onChanged:(_)=>setState((){}),decoration:InputDecoration(counterText:'',hintText:'Tulis cerita atau pertanyaanmu...',filled:true,fillColor:Colors.white,border:OutlineInputBorder(borderRadius:BorderRadius.circular(28),borderSide:BorderSide.none),contentPadding:const EdgeInsets.symmetric(horizontal:18,vertical:14)))),const SizedBox(width:8),CircleAvatar(radius:26,backgroundColor:_sky,child:IconButton(onPressed:_sending?_stop:()=>_send(),icon:Icon(_sending?Icons.stop:Icons.arrow_upward,color:Colors.white)))]) ])),
  ]))));}
  Widget _empty()=>SingleChildScrollView(padding:const EdgeInsets.all(18),child:Column(children:[
    Container(width:double.infinity,padding:const EdgeInsets.all(22),decoration:BoxDecoration(gradient:const LinearGradient(colors:[_blue,_sky]),borderRadius:BorderRadius.circular(26),boxShadow:[BoxShadow(color:_blue.withOpacity(.2),blurRadius:20,offset:const Offset(0,10))]),child:Column(children:[const Icon(Icons.auto_awesome,size:38,color:Colors.white),const SizedBox(height:12),const Text('Halo, Sahabat DesaPay!',style:TextStyle(color:Colors.white,fontSize:21,fontWeight:FontWeight.w800)),const SizedBox(height:6),const Text('Mau cerita, tanya sesuatu, atau butuh ide hari ini?',textAlign:TextAlign.center,style:TextStyle(color:Colors.white)),const SizedBox(height:18),LinearProgressIndicator(value:_dailyLimit==0?0:_remaining/_dailyLimit,minHeight:5,backgroundColor:Colors.white30,color:Colors.white,borderRadius:BorderRadius.circular(8))])),
    const SizedBox(height:26),const Align(alignment:Alignment.centerLeft,child:Text('Mulai cepat',style:TextStyle(fontWeight:FontWeight.w800,fontSize:16,color:_ink))),const SizedBox(height:12),
    GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.42,children:[for(final p in ['Lagi capek kerja nih','Ide masak hemat hari ini','Cara isi saldo DesaPay','Kasih semangat dong'])InkWell(onTap:()=>_send(p),borderRadius:BorderRadius.circular(20),child:Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(20),border:Border.all(color:const Color(0xFFE7ECF4))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[Text(p,style:const TextStyle(fontWeight:FontWeight.w800,color:_ink)),const SizedBox(height:8),const Text('Mulai ngobrol',style:TextStyle(color:_muted,fontSize:12))])))]),
    const SizedBox(height:24),const Text('Balasan diproses aman melalui Supabase Edge Function. 6 pesan konteks · 20 chat gratis per hari.',textAlign:TextAlign.center,style:TextStyle(color:_muted,height:1.5,fontSize:12)),
  ]));
}
class _ChatException implements Exception{final Map<String,dynamic> data;int get status=>(data['_status'] as int?)??400;_ChatException(this.data);@override String toString()=>data['message']?.toString()??'Chat gagal';}
