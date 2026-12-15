import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

/// The browser downloads the file.
Future<bool> saveAndOpenFile(Uint8List bytes, String fileName, String mime) async {
  try {
    final data = 'data:$mime;base64,${base64Encode(bytes)}';
    final script = '(function(d,n){fetch(d).then(function(r){return r.blob()}).then(function(b){'
        'var u=URL.createObjectURL(b),a=document.createElement("a");a.href=u;a.download=n;document.body.appendChild(a);a.click();'
        'setTimeout(function(){URL.revokeObjectURL(u);a.remove()},60000)})})(${jsonEncode(data)},${jsonEncode(fileName)})';
    globalContext.callMethod<JSAny?>('eval'.toJS, script.toJS);
    return true;
  } catch (_) {
    return false;
  }
}
