import 'package:flutter/material.dart';
import '../services/sahabat_desapay_service.dart';

class AdminSahabatDesaPayPage extends StatefulWidget {
 const AdminSahabatDesaPayPage({super.key});
 @override State<AdminSahabatDesaPayPage> createState()=>_AdminSahabatDesaPayPageState();
}
class _AdminSahabatDesaPayPageState extends State<AdminSahabatDesaPayPage>{
 bool _loading=true,_busy=false,_enabled=true; int _limit=20,_context=6,_tokens=180; String _tone='santai'; final _maintenance=TextEditingController(text:'Sahabat DesaPay sedang istirahat sebentar. Coba lagi nanti ya.');
 @override void initState(){super.initState();_load();}
 @override void dispose(){_maintenance.dispose();super.dispose();}
 Future<void> _load()async{try{final q=await SahabatDesaPayService.status();if(mounted)setState(()=>_enabled=q.enabled); }catch(_){} if(mounted)setState(()=>_loading=false);}
 Future<void> _save()async{setState(()=>_busy=true);try{await SahabatDesaPayService.updateAdminConfig({'enabled':_enabled,'daily_limit':_limit,'max_context_messages':_context,'max_output_tokens':_tokens,'default_tone':_tone,'maintenance_message':_maintenance.text.trim()});if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Konfigurasi Sahabat DesaPay tersimpan.')));}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Gagal menyimpan: $e')));}finally{if(mounted)setState(()=>_busy=false);}}
 @override Widget build(BuildContext context){if(_loading)return const Center(child:CircularProgressIndicator());return ListView(padding:const EdgeInsets.all(24),children:[
 const Text('Sahabat DesaPay · AI Assistant',style:TextStyle(fontSize:24,fontWeight:FontWeight.w800)),const SizedBox(height:6),const Text('Kelola ketersediaan, kuota, konteks, dan biaya respons AI secara global.'),
 const SizedBox(height:20),Card(child:SwitchListTile(title:const Text('Aktifkan Sahabat DesaPay',style:TextStyle(fontWeight:FontWeight.w700)),subtitle:const Text('Kontrol aktif/nonaktif berlaku untuk seluruh pengguna.'),value:_enabled,onChanged:(v)=>setState(()=>_enabled=v))),
 const SizedBox(height:12),_number('Kuota chat gratis per pengguna / hari',_limit,0,500,(v)=>setState(()=>_limit=v)),_number('Batas konteks pesan',_context,1,12,(v)=>setState(()=>_context=v)),_number('Maksimum output token',_tokens,32,2048,(v)=>setState(()=>_tokens=v)),
 const SizedBox(height:12),const Text('Gaya bahasa default',style:TextStyle(fontWeight:FontWeight.w700)),DropdownButtonFormField<String>(value:_tone,items:const [DropdownMenuItem(value:'santai',child:Text('Santai')),DropdownMenuItem(value:'seimbang',child:Text('Seimbang')),DropdownMenuItem(value:'solutif',child:Text('Solutif'))],onChanged:(v)=>setState(()=>_tone=v??'santai')),
 const SizedBox(height:16),TextField(controller:_maintenance,maxLength:240,maxLines:3,decoration:const InputDecoration(labelText:'Pesan perawatan',border:OutlineInputBorder())),
 const SizedBox(height:18),FilledButton.icon(onPressed:_busy?null:_save,icon:const Icon(Icons.save_outlined),label:Text(_busy?'Menyimpan...':'Simpan konfigurasi')),
 ]);}
 Widget _number(String label,int value,int min,int max,ValueChanged<int> onChanged)=>Card(margin:const EdgeInsets.only(bottom:10),child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:const TextStyle(fontWeight:FontWeight.w700)),Row(children:[IconButton(onPressed:value>min?()=>onChanged(value-1):null,icon:const Icon(Icons.remove_circle_outline)),Expanded(child:Slider(value:value.toDouble(),min:min.toDouble(),max:max.toDouble(),divisions:max-min,onChanged:(v)=>onChanged(v.round()))),IconButton(onPressed:value<max?()=>onChanged(value+1):null,icon:const Icon(Icons.add_circle_outline)),Text('$value',style:const TextStyle(fontWeight:FontWeight.w800))]) ])));
}
