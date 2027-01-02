import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../ai_engine/theme/sahabat_theme_tokens.dart';
import 'sahabat_markdown_view.dart';

class SahabatMessageTile extends StatelessWidget {
  const SahabatMessageTile({super.key,required this.text,required this.isUser,required this.streaming,this.onRegenerate});
  final String text; final bool isUser; final bool streaming; final VoidCallback? onRegenerate;
  @override Widget build(BuildContext context) {
    final t=SahabatThemeTokens.of(context);
    if(isUser)return Align(alignment:Alignment.centerRight,child:ConstrainedBox(
      constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(context).width*.82),
      child:Container(margin:const EdgeInsets.only(bottom:18),padding:const EdgeInsets.symmetric(horizontal:16,vertical:12),
        decoration:BoxDecoration(color:t.userBubbleBg,borderRadius:BorderRadius.circular(21)),
        child:Text(text,style:TextStyle(color:t.userBubbleText,fontSize:15,height:1.45,letterSpacing:-.1)))));
    return RepaintBoundary(child:Padding(padding:const EdgeInsets.fromLTRB(0,8,0,18),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        SahabatMarkdownView(text:text,textColor:t.textPrimary,mutedColor:t.textSecondary,
          codeBgColor:t.surfaceElevated,borderColor:t.borderHairline,accentColor:t.accent),
        if(streaming&&text.isNotEmpty) ...[const SizedBox(height:5),SahabatStreamingPulse(color:t.accent)],
        if(!streaming&&text.isNotEmpty)Row(children:[
          IconButton(tooltip:'Salin jawaban',onPressed:(){Clipboard.setData(ClipboardData(text:text));HapticFeedback.selectionClick();},
            icon:Icon(Icons.copy_rounded,size:17,color:t.textSecondary)),
          if(onRegenerate!=null)IconButton(tooltip:'Buat ulang',onPressed:onRegenerate,
            icon:Icon(Icons.refresh_rounded,size:18,color:t.textSecondary)),
        ]),
      ])));
  }
}

class SahabatStreamingPulse extends StatefulWidget {
  const SahabatStreamingPulse({super.key,required this.color});
  final Color color;
  @override State<SahabatStreamingPulse> createState()=>_SahabatStreamingPulseState();
}
class _SahabatStreamingPulseState extends State<SahabatStreamingPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller=AnimationController(vsync:this,duration:const Duration(milliseconds:850))..repeat(reverse:true);
  @override void dispose(){_controller.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>FadeTransition(
    opacity:Tween<double>(begin:.28,end:1).animate(_controller),
    child:Container(width:7,height:7,decoration:BoxDecoration(color:widget.color,shape:BoxShape.circle)));
}
