import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/ai_metrics.dart';
import 'package:hanasand_desktop/destinations.dart';
import 'package:hanasand_desktop/session.dart';

void main() {
  group('AI Metrics route and response contracts', () {
    test('Swift /system/ai route resolves to AI Metrics', () {
      expect(Destination.matches(Destination.values, '/system/ai').first,
          Destination.aiMetrics);
      expect(Destination.aiMetrics.requiresSession, isTrue);
    });

    test('visual review economics endpoint returns the expected envelope',
        () async {
      final response =
          await DesktopSession.visualReview().getWebsiteAiEconomics();
      expect(response, isA<Map>());
      final map = response as Map;
      expect(map['windowDays'], 30);
      expect((map['reliability'] as Map)['promptTiming'], isA<Map>());
      expect((map['reliability'] as Map)['queueDepth'], isA<List>());
    });

    test('model telemetry accepts connected clients and rejects invalid rows',
        () {
      final clients = AiMetricsPane.parseClients({
        'connected': [
          {
            'name': 'local-model',
            'model': {'status': 'ready', 'tps': 12.5}
          }
        ]
      });
      expect(clients.single['name'], 'local-model');
      expect(
          () => AiMetricsPane.parseClients({
                'connected': [null]
              }),
          throwsFormatException);
    });

    test('live model events accept Swift text and binary JSON frames', () {
      const frame = '{"type":"snapshot","clients":[]}';
      expect(AiMetricsPane.decodeSocketEvent(frame)?['type'], 'snapshot');
      expect(
          AiMetricsPane.decodeSocketEvent(utf8.encode(frame))?['type'],
          'snapshot');
      expect(AiMetricsPane.decodeSocketEvent([0xff]), isNull);
      expect(AiMetricsPane.decodeSocketEvent('[]'), isNull);
      expect(
          AiMetricsPane.decodeSocketEvent(
              List<String>.filled(2 * 1024 * 1024 + 1, 'x').join()),
          isNull);
    });

    test('economics validates the queue and keeps active rows only', () {
      final parsed = AiMetricsPane.parseEconomics({
        'windowDays': 30,
        'reliability': {
          'promptTiming': {
            'p50FirstUsefulOutputMs': 400,
            'p95FirstUsefulOutputMs': 900,
            'sampleCount': 8
          },
          'queueDepth': [
            {'status': 'running', 'count': 2, 'lane': 'gpu-1'},
            {'status': 'complete', 'count': 0}
          ]
        }
      });
      expect(parsed.$1, 30);
      expect(parsed.$2, 400);
      expect(parsed.$3, 900);
      expect(parsed.$4, 8);
      expect(parsed.$5, hasLength(1));
      expect(() => AiMetricsPane.parseEconomics({'reliability': {}}),
          throwsFormatException);
    });

    test('container parser accepts both documented response shapes', () {
      final parsed = AiMetricsPane.parseContainers({
        'data': {
          'containers': [
            {
              'name': 'ai-runtime',
              'image': 'hanasand/model:stable',
              'status': 'running'
            },
            {'name': 'web', 'image': 'nginx', 'status': 'running'}
          ],
          'unavailable_reason': ''
        }
      });
      expect(parsed.$1, hasLength(1));
      expect(parsed.$1.single['name'], 'ai-runtime');
    });
  });
}
