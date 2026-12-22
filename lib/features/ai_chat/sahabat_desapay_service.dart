import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'hybrid_backend_service.dart';

class SahabatQuota {
  final bool enabled;
  final int remaining, dailyLimit, used, contextMessages, maxOutputTokens;
  final String defaultTone, maintenanceMessage;
  const SahabatQuota({required this.enabled,required this.remaining,required this.dailyLimit,required this.used,required this.contextMessages,required this.maxOutputTokens,required this.defaultTone,this.maintenanceMessage=''});
  factory SahabatQuota.fromMap(Map data)=>SahabatQuota(
    enabled:data['enabled']==true,remaining:(data['remaining'] as num? ?? 0).toInt(),
    dailyLimit:(data['dailyLimit'] as num? ?? 20).toInt(),used:(data['used'] as num? ?? 0).toInt(),
    contextMessages:(data['contextMessages'] as num? ?? 6).toInt(),maxOutputTokens:(data['maxOutputTokens'] as num? ?? 180).toInt(),
    defaultTone:(data['defaultTone'] ?? 'santai').toString(),maintenanceMessage:(data['maintenanceMessage'] ?? '').toString());
}
class SahabatReply { final String text; final String? actionLabel,actionTarget; final int remaining;
 const SahabatReply(this.text,{this.actionLabel,this.actionTarget,this.remaining=0});
}
class SahabatDesaPayService {
 static const functionName='sahabat-desapay';
 static Future<Map<String,String>> _headers() async {
  final user=FirebaseAuth.instance.currentUser;
  if(user==null) throw StateError('Sesi login berakhir. Silakan masuk kembali.');
  final token=await user.getIdToken();
  if(token==null || token.isEmpty) throw StateError('Token login tidak tersedia.');
  return {'Authorization':'Bearer $token'};
 }
 static Future<SahabatQuota> status() async {
  if(!HybridBackendService.isConfigured) throw StateError('Backend DesaPay belum dikonfigurasi.');
  final res=await HybridBackendService.client.functions.invoke(functionName,method:HttpMethod.get,headers:await _headers());
  if(res.data is! Map) throw StateError('Respons status Sahabat tidak valid.');
  return SahabatQuota.fromMap(res.data as Map);
 }
 static Future<SahabatReply> send({required String message,required List<Map<String,String>> history,required int contextLimit,required String tone}) async {
  final res=await HybridBackendService.client.functions.invoke(functionName,headers:await _headers(),body:{'message':message,'history':history,'contextLimit':contextLimit,'tone':tone});
  final data=res.data is Map ? Map<String,dynamic>.from(res.data as Map) : <String,dynamic>{};
  if(res.status==429) throw SahabatQuotaException((data['message'] ?? 'Kuota ngobrol gratis hari ini sudah habis nih. Yuk transaksi atau balik lagi besok ya!').toString());
  if(res.status>=400) throw SahabatQuotaException((data['message'] ?? data['error'] ?? 'Sahabat DesaPay belum bisa membalas.').toString());
  final action=data['action'];
  return SahabatReply((data['reply'] ?? '').toString(),actionLabel:action is Map ? action['label']?.toString() : null,actionTarget:action is Map ? action['target']?.toString() : null,remaining:(data['remaining'] as num? ?? 0).toInt());
 }
 static Future<void> updateAdminConfig(Map<String,dynamic> config) async {
  final res=await HybridBackendService.client.functions.invoke(functionName,headers:await _headers(),body:{'adminAction':'update_config','config':config});
  if(res.status>=400) throw StateError('Gagal menyimpan konfigurasi Sahabat DesaPay.');
 }
}
class SahabatQuotaException implements Exception { final String message; const SahabatQuotaException(this.message); @override String toString()=>message; }
