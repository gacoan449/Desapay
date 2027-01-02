import 'dart:async';
class SmoothTextRevealPacer {
  SmoothTextRevealPacer({required this.onFrame});
  final void Function(String visibleText) onFrame;
  bool get isRevealing => _visibleLen < _target.length;
  Timer? _timer; String _target=''; int _visibleLen=0;
  void updateTarget(String fullText,{bool immediate=false}) {
    final prefix=_target.substring(0,_visibleLen.clamp(0,_target.length) as int);
    if(immediate||!fullText.startsWith(prefix)){_target=fullText;_visibleLen=fullText.length;_stopTimer();onFrame(_target);return;}
    _target=fullText;
    if(_visibleLen<_target.length){_timer??=Timer.periodic(const Duration(milliseconds:18),(_)=>_tick());}
  }
  void _tick(){
    final backlog=_target.length-_visibleLen;if(backlog<=0){_stopTimer();return;}
    final step=backlog<=20?2:backlog<=80?4:backlog<=240?10:(backlog/12).ceil();
    var next=(_visibleLen+step).clamp(0,_target.length) as int;
    if(next>0&&next<_target.length){final unit=_target.codeUnitAt(next-1);if(unit>=0xD800&&unit<=0xDBFF)next=(next+1).clamp(0,_target.length) as int;}
    _visibleLen=next;onFrame(_target.substring(0,_visibleLen));if(_visibleLen>=_target.length)_stopTimer();
  }
  void flush(){_stopTimer();if(_visibleLen>=_target.length)return;_visibleLen=_target.length;onFrame(_target);}
  void reset(){_stopTimer();_target='';_visibleLen=0;}
  void _stopTimer(){_timer?.cancel();_timer=null;}
  void dispose()=>_stopTimer();
}
