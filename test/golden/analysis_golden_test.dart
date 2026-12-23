@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proxypin/analysis/request_sample.dart';
import 'package:proxypin/analysis/traffic_analysis.dart';
import 'package:proxypin/network/http/http.dart';
import 'package:proxypin/ui/mobile/analysis/analysis_page.dart';

/// 把测试里的默认方块字体换成真字体，截图才有参考价值。
///
/// 界面里 endpoint 路径和差异路径用的是 monospace，测试环境没有这个字体族，
/// 不显式注册就会渲染成方块，所以同一个字体也要注册到 'monospace' 名下。
Future<void> _loadFonts() async {
  var root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) {
    return;
  }
  var dir = Directory('$root/bin/cache/artifacts/material_fonts');
  if (!dir.existsSync()) {
    return;
  }

  Future<void> load(String family, List<String> candidates) async {
    var loader = FontLoader(family);
    var loaded = false;
    for (var name in candidates) {
      var file = File('${dir.path}/$name');
      if (file.existsSync()) {
        var bytes = await file.readAsBytes();
        loader.addFont(Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)));
        loaded = true;
      }
    }
    if (loaded) {
      await loader.load();
    }
  }

  var sans = ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'];
  var mono = ['RobotoMono-Regular.ttf', 'RobotoMono-Medium.ttf'];

  await load('Roboto', sans);
  await load('monospace', mono);
  if (!File('${dir.path}/RobotoMono-Regular.ttf').existsSync()) {
    // 没有等宽字体时用同一套 Roboto，至少字是看得见的
    await load('monospace', sans);
  }
}

HttpRequest _request(String url, {String method = 'GET', int status = 200, String? body, int durationMs = 120}) {
  var request = HttpRequest(method == 'POST' ? HttpMethod.post : HttpMethod.get, url);
  request.requestTime = DateTime(2026, 1, 1);
  var response = HttpResponse(HttpStatus(status, 'OK'));
  if (body != null) {
    response.body = utf8.encode(body);
  }
  response.responseTime = request.requestTime.add(Duration(milliseconds: durationMs));
  request.response = response;
  return request;
}

List<HttpRequest> _sampleTraffic() => [
      _request('https://api.shop.test/v1/users/1',
          body: '{"id":1,"name":"Ahmed","email":"ahmed@shop.test","role":"admin","orders":3}', durationMs: 142),
      _request('https://api.shop.test/v1/users/2',
          body: '{"id":2,"name":"Sara","role":"customer","orders":0}', durationMs: 98),
      _request('https://api.shop.test/v1/orders/8812',
          body: '{"id":8812,"total":249.5,"currency":"EGP","items":[{"sku":"A-1","qty":2}]}', durationMs: 210),
      _request('https://api.shop.test/v1/orders/8813', status: 404, body: '{"error":"not_found"}', durationMs: 64),
      _request('https://cdn.shop.test/img/logo.png', durationMs: 35),
      _request('https://api.shop.test/v1/session', method: 'POST', status: 201, body: '{"token":"abc123"}', durationMs: 180),
    ];

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  Future<void> pumpAt(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: ThemeData(useMaterial3: true), home: child));
    await tester.pumpAndSettle();
  }

  testWidgets('endpoint list', (tester) async {
    var endpoints = TrafficAnalysis.analyze(_sampleTraffic().map((r) => RequestSample.fromHttpRequest(r)));
    await pumpAt(
      tester,
      Scaffold(
        appBar: AppBar(title: const Text('API analysis'), actions: const [Icon(Icons.ios_share)]),
        body: ListView.builder(
          itemCount: endpoints.length,
          itemBuilder: (context, index) => EndpointTile(endpoint: endpoints[index], selected: index == 0),
        ),
      ),
    );
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/01-endpoint-list.png'));
  });

  testWidgets('endpoint detail', (tester) async {
    var endpoints = TrafficAnalysis.analyze(_sampleTraffic().map((r) => RequestSample.fromHttpRequest(r)));
    var users = endpoints.firstWhere((endpoint) => endpoint.pathTemplate == '/v1/users/{id}');
    await pumpAt(tester, EndpointAnalysisPage(endpoint: users));
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/02-endpoint-detail.png'));
  });

  testWidgets('compare two responses', (tester) async {
    var endpoints = TrafficAnalysis.analyze(_sampleTraffic().map((r) => RequestSample.fromHttpRequest(r)));
    var users = endpoints.firstWhere((endpoint) => endpoint.pathTemplate == '/v1/users/{id}');
    var samples = users.group.samples;

    await pumpAt(tester, EndpointAnalysisPage(endpoint: users));

    var checkboxes = find.byType(CheckboxListTile);
    await tester.tap(checkboxes.at(0));
    await tester.pumpAndSettle();
    await tester.tap(checkboxes.at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();

    expect(samples.length, greaterThanOrEqualTo(2));
    await expectLater(find.byType(Scaffold).last, matchesGoldenFile('goldens/03-compare.png'));
  });
}
