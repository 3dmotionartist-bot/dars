// Web app: records the call's own sound tracks with the browser's MediaRecorder (feature 7, lesson recording).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

const _setup = r'''
(function () {
  if (window.darsRec) return;
  window.darsRec = {
    recs: {},
    start: function (kind, stream) {
      try {
        if (this.recs[kind]) return 'ok';
        var tracks = stream && stream.getAudioTracks ? stream.getAudioTracks() : [];
        if (!tracks.length || !window.MediaRecorder) return 'unsupported';
        var s = new MediaStream(tracks);
        var types = ['audio/webm;codecs=opus', 'audio/ogg;codecs=opus', 'audio/mp4', 'audio/webm'];
        var m = '';
        for (var i = 0; i < types.length; i++) { if (MediaRecorder.isTypeSupported(types[i])) { m = types[i]; break; } }
        var opts = { audioBitsPerSecond: 32000 };
        if (m) opts.mimeType = m;
        var r = new MediaRecorder(s, opts);
        var o = { r: r, chunks: [], t0: Date.now(), mime: r.mimeType || m || 'audio/webm' };
        r.ondataavailable = function (e) { if (e.data && e.data.size) o.chunks.push(e.data); };
        r.start(1000);
        this.recs[kind] = o;
        return 'ok';
      } catch (e) { return 'error'; }
    },
    stop: function (kind) {
      var self = this;
      return new Promise(function (res) {
        var o = self.recs[kind];
        if (!o) { res(null); return; }
        delete self.recs[kind];
        var done = async function () {
          try {
            if (!o.chunks.length) { res(null); return; }
            var blob = new Blob(o.chunks, { type: o.mime });
            var buf = await blob.arrayBuffer();
            var ext = o.mime.indexOf('mp4') >= 0 ? 'm4a' : (o.mime.indexOf('ogg') >= 0 ? 'ogg' : 'webm');
            res({ bytes: new Uint8Array(buf), ms: Date.now() - o.t0, ext: ext });
          } catch (e) { res(null); }
        };
        if (o.r.state === 'inactive') { done(); return; }
        o.r.onstop = done;
        try { o.r.stop(); } catch (e) { done(); }
      });
    }
  };
})();
''';

JSObject? _rec() {
  try {
    if (!globalContext.has('darsRec')) globalContext.callMethod<JSAny?>('eval'.toJS, _setup.toJS);
    return globalContext['darsRec'] as JSObject?;
  } catch (_) {
    return null;
  }
}

/// The browser's MediaStream behind flutter_webrtc's stream (web build only).
JSAny? _js(Object? stream) {
  if (stream == null) return null;
  try {
    // ignore: avoid_dynamic_calls
    final j = (stream as dynamic).jsStream;
    return j as JSAny?;
  } catch (_) {
    return null;
  }
}

Future<String> start(String kind, Object? stream) async {
  final r = _rec();
  final js = _js(stream);
  if (r == null || js == null) return 'unsupported';
  final v = r.callMethod<JSAny?>('start'.toJS, kind.toJS, js).dartify();
  return v is String ? v : 'error';
}

Future<(Uint8List, int, String)?> stop(String kind) async {
  final r = _rec();
  if (r == null) return null;
  final v = await r.callMethod<JSPromise<JSAny?>>('stop'.toJS, kind.toJS).toDart;
  if (v.isUndefinedOrNull) return null;
  final o = v as JSObject;
  return (
    o.getProperty<JSUint8Array>('bytes'.toJS).toDart,
    o.getProperty<JSNumber>('ms'.toJS).toDartInt,
    o.getProperty<JSString>('ext'.toJS).toDart,
  );
}
