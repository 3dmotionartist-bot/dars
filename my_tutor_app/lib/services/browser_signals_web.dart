// Web app: read the device signals the browser gives (user agent, pointer, hover, touch points, screen).
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

const _script = '''(function(){var n=navigator,m=function(q){try{return matchMedia(q).matches}catch(e){return false}};
return JSON.stringify({ua:n.userAgent||'',uaMobile:(n.userAgentData&&typeof n.userAgentData.mobile==='boolean')?n.userAgentData.mobile:null,
platform:n.platform||'',touch:n.maxTouchPoints||0,pointerFine:m('(pointer: fine)'),hover:m('(hover: hover)'),
screenW:(screen&&screen.width)||0,screenH:(screen&&screen.height)||0});})()''';

Map<String, Object?> browserSignals() {
  try {
    final r = globalContext.callMethod<JSAny?>('eval'.toJS, _script.toJS);
    final s = (r as JSString?)?.toDart;
    return s == null ? const {} : Map<String, Object?>.from(jsonDecode(s) as Map);
  } catch (_) {
    return const {};
  }
}
