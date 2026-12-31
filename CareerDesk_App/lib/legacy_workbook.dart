import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

// The existing application's SheetJS library is used only as an offline BIFF
// parser for legacy .xls files. All app screens and import review are Flutter.
Future<Map<String, List<List<String>>>> readLegacyWorkbook(
  Uint8List bytes,
) async {
  if (bytes.length > 40 * 1024 * 1024)
    throw Exception('Choose a spreadsheet smaller than 40 MB.');
  final controller = WebViewController();
  final ready = Completer<void>();
  final finished = Completer<Map<String, List<List<String>>>>();
  final sheets = <String, List<List<String>>>{};
  await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
  await controller.addJavaScriptChannel(
    'CareerDeskWorkbook',
    onMessageReceived: (message) {
      try {
        final value = jsonDecode(message.message) as Map<String, dynamic>;
        if (value['error'] != null) {
          if (!finished.isCompleted)
            finished.completeError(Exception(value['error']));
          return;
        }
        if (value['done'] == true) {
          if (!finished.isCompleted) finished.complete(sheets);
          return;
        }
        final sheet = value['sheet'] as String;
        final rows = (value['rows'] as List)
            .map(
              (row) =>
                  (row as List).map((cell) => cell?.toString() ?? '').toList(),
            )
            .toList();
        sheets.putIfAbsent(sheet, () => []).addAll(rows);
      } catch (e) {
        if (!finished.isCompleted) finished.completeError(e);
      }
    },
  );
  await controller.setNavigationDelegate(
    NavigationDelegate(
      onNavigationRequest: (request) =>
          request.url.startsWith('about:blank') ||
              request.url.startsWith('data:text/html')
          ? NavigationDecision.navigate
          : NavigationDecision.prevent,
      onPageFinished: (_) {
        if (!ready.isCompleted) ready.complete();
      },
    ),
  );
  await controller.loadHtmlString(
    '<!doctype html><html><head></head><body></body></html>',
  );
  await ready.future.timeout(const Duration(seconds: 20));
  await controller.runJavaScript(
    await rootBundle.loadString('assets/xlsx.full.min.js'),
  );
  await controller.runJavaScript('window.careerdeskChunks = [];');
  final encoded = base64Encode(bytes);
  for (var start = 0; start < encoded.length; start += 200000) {
    final end = (start + 200000).clamp(0, encoded.length).toInt();
    await controller.runJavaScript(
      'window.careerdeskChunks.push(${jsonEncode(encoded.substring(start, end))});',
    );
  }
  await controller.runJavaScript(
    '''(function(){try{var workbook=XLSX.read(window.careerdeskChunks.join(''),{type:'base64'});window.careerdeskChunks=[];workbook.SheetNames.forEach(function(name){var rows=XLSX.utils.sheet_to_json(workbook.Sheets[name],{header:1,defval:'',raw:false});if(rows.length>100001)throw Error('Import at most 100,000 rows.');if(!rows.length)CareerDeskWorkbook.postMessage(JSON.stringify({sheet:name,rows:[]}));for(var i=0;i<rows.length;i+=100)CareerDeskWorkbook.postMessage(JSON.stringify({sheet:name,rows:rows.slice(i,i+100)}));});CareerDeskWorkbook.postMessage(JSON.stringify({done:true}));}catch(error){CareerDeskWorkbook.postMessage(JSON.stringify({error:String(error.message||error)}));}})();''',
  );
  return finished.future.timeout(const Duration(minutes: 2));
}
