import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/race_live/myrace_client.dart';
import 'package:ultra_run_calc/features/race_live/race_live_dialog.dart';
import 'package:ultra_run_calc/features/race_live/race_result_client.dart';
import 'package:ultra_run_calc/theme/app_colors.dart';

Map<String, dynamic> _fixture(String name) {
  return jsonDecode(File('test/fixtures/$name').readAsStringSync())
      as Map<String, dynamic>;
}

http.Response _jsonResponse(Object body) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    200,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpDialog(
    WidgetTester tester, {
    required RaceResultClient client,
    String distanceName = 'K40',
    double? finishDistanceKm = 40.7,
  }) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RaceLiveDialog(
            eventName: 'Mad Fox Ultra',
            distanceName: distanceName,
            finishDistanceKm: finishDistanceKm,
            client: client,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  RaceResultClient boardClient({void Function()? onListRequest}) {
    return RaceResultClient(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/config')) {
          return _jsonResponse(_fixture('race_result_config.json'));
        }
        onListRequest?.call();
        return _jsonResponse(_fixture('race_result_list.json'));
      }),
    );
  }

  testWidgets('connects, shows user place, top-10 and neighbors with gaps', (
    tester,
  ) async {
    await pumpDialog(tester, client: boardClient());
    await tester.enterText(
      find.byKey(const ValueKey('race-live-event-input')),
      'https://my.raceresult.com/432812/',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-connect')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('race-live-link')), findsOneWidget);
    expect(find.text('RaceResult 432812 · К40'), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-screen')), findsNothing);
    expect(find.byKey(const ValueKey('race-live-live-switch')), findsNothing);
    expect(find.text(AppStrings.raceLiveTop), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('race-live-bib-input')),
      '115',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-refresh')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('race-live-screen')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-bib-input')), findsNothing);
    expect(find.text('Номер 115 · место 15'), findsOneWidget);
    expect(find.text(AppStrings.raceLiveTop), findsOneWidget);
    expect(find.text(AppStrings.raceLiveAhead), findsOneWidget);
    expect(find.text(AppStrings.raceLiveBehind), findsOneWidget);
    expect(find.text('-1:10:00'), findsOneWidget);
    expect(find.text('-0:05:00'), findsOneWidget);
    expect(find.text('+0:05:00'), findsOneWidget);
    expect(find.textContaining('Участник'), findsNothing);
    expect(find.byKey(const ValueKey('race-live-updated')), findsOneWidget);
    expect(find.text(AppStrings.raceLiveCpColumn), findsWidgets);
    expect(find.text(AppStrings.raceLiveKmColumn), findsWidgets);
    expect(find.text(AppStrings.raceLiveTimeColumn), findsWidgets);
    expect(find.text(AppStrings.raceLiveFinish), findsWidgets);
    expect(find.text('40.7'), findsWidgets);
    expect(find.text('04:10:00'), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-user-115')), findsOneWidget);
  });

  testWidgets('shows checkpoint number, km and time in rows', (tester) async {
    final list = _fixture('race_result_list.json');
    void updateLabels(dynamic node) {
      if (node is Map) {
        for (final value in node.values) {
          updateLabels(value);
        }
      } else if (node is List) {
        if (node.length >= 10 &&
            (node.first is String || node.first is num) &&
            node[1] is String) {
          node[10] = '14.8km - Александрова гора';
        } else {
          for (final value in node) {
            updateLabels(value);
          }
        }
      }
    }

    updateLabels(list['data']);
    final client = RaceResultClient(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/config')) {
          return _jsonResponse(_fixture('race_result_config.json'));
        }
        return _jsonResponse(list);
      }),
    );
    await pumpDialog(tester, client: client);
    await tester.enterText(
      find.byKey(const ValueKey('race-live-event-input')),
      '432812',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-connect')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('race-live-bib-input')),
      '115',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-refresh')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.raceLiveCp(1)), findsWidgets);
    expect(find.text('14.8'), findsWidgets);
    expect(find.text('04:10:00'), findsOneWidget);
    expect(find.text(AppStrings.raceLiveFinish), findsNothing);
  });

  testWidgets('user in top-10 is highlighted and sits between neighbors', (
    tester,
  ) async {
    await pumpDialog(tester, client: boardClient());
    await tester.enterText(
      find.byKey(const ValueKey('race-live-event-input')),
      '432812',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-connect')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('race-live-bib-input')),
      '105',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-refresh')));
    await tester.pumpAndSettle();

    expect(find.text('Номер 105 · место 5'), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-top-105')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-user-105')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-ahead-105')), findsNothing);
    expect(find.byKey(const ValueKey('race-live-behind-105')), findsNothing);

    final ahead = tester.getTopLeft(
      find.byKey(const ValueKey('race-live-ahead-104')),
    );
    final user = tester.getTopLeft(
      find.byKey(const ValueKey('race-live-user-105')),
    );
    final behind = tester.getTopLeft(
      find.byKey(const ValueKey('race-live-behind-106')),
    );
    expect(ahead.dy, lessThan(user.dy));
    expect(user.dy, lessThan(behind.dy));
  });

  testWidgets('user on first place is top-1 and first among neighbors', (
    tester,
  ) async {
    await pumpDialog(tester, client: boardClient());
    await tester.enterText(
      find.byKey(const ValueKey('race-live-event-input')),
      '432812',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-connect')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('race-live-bib-input')),
      '101',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-refresh')));
    await tester.pumpAndSettle();

    expect(find.text('Номер 101 · место 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-top-101')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-user-101')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-ahead-102')), findsNothing);
    expect(find.byKey(const ValueKey('race-live-behind-102')), findsOneWidget);

    final user = tester.getTopLeft(
      find.byKey(const ValueKey('race-live-user-101')),
    );
    final behind = tester.getTopLeft(
      find.byKey(const ValueKey('race-live-behind-102')),
    );
    expect(user.dy, lessThan(behind.dy));
  });

  testWidgets('friends are highlighted and appended where needed', (
    tester,
  ) async {
    var listRequests = 0;
    await pumpDialog(
      tester,
      client: boardClient(
        onListRequest: () {
          listRequests++;
        },
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('race-live-event-input')),
      '432812',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-connect')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('race-live-bib-input')),
      '115',
    );
    await tester.enterText(
      find.byKey(const ValueKey('race-live-friends-input')),
      '103, 128',
    );
    await tester.pumpAndSettle();
    expect(listRequests, 0);

    await tester.tap(find.byKey(const ValueKey('race-live-refresh')));
    await tester.pumpAndSettle();
    expect(listRequests, 1);
    expect(find.byKey(const ValueKey('race-live-screen')), findsOneWidget);

    // 103 в топ-10 — выделен, но не продублирован впереди.
    expect(find.byKey(const ValueKey('race-live-top-103')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-ahead-103')), findsNothing);
    final friendTopRow = tester.widget<Container>(
      find.byKey(const ValueKey('race-live-top-103')),
    );
    expect(friendTopRow.color, AppColors.surfaceRaised);
    final friendTopText = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('race-live-top-103')),
        matching: find.text('103'),
      ),
    );
    expect(friendTopText.style?.color, AppColors.focus);

    // 128 дальше ближайших позади — дописан после них.
    expect(find.byKey(const ValueKey('race-live-behind-128')), findsOneWidget);
    final lastNearest = tester.getTopLeft(
      find.byKey(const ValueKey('race-live-behind-125')),
    );
    final appendedFriend = tester.getTopLeft(
      find.byKey(const ValueKey('race-live-behind-128')),
    );
    expect(lastNearest.dy, lessThan(appendedFriend.dy));

    // Обычная строка без выделения.
    final normalRow = tester.widget<Container>(
      find.byKey(const ValueKey('race-live-top-101')),
    );
    expect(normalRow.color, isNull);

    // Возврат в диалог ввода: там только поля и чипы друзей.
    await tester.tap(find.byKey(const ValueKey('race-live-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('race-live-screen')), findsNothing);
    expect(find.byKey(const ValueKey('race-live-friend-103')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-friend-128')), findsOneWidget);

    // Удаление друга перестраивает кэш без сетевого запроса.
    await tester.tap(find.byKey(const ValueKey('race-live-friend-128')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('race-live-friend-remove-128')));
    await tester.pumpAndSettle();
    expect(listRequests, 1);
    expect(find.byKey(const ValueKey('race-live-friend-128')), findsNothing);
    expect(find.byKey(const ValueKey('race-live-friend-103')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('race-live-refresh')));
    await tester.pumpAndSettle();
    expect(listRequests, 2);
    expect(find.byKey(const ValueKey('race-live-screen')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-behind-128')), findsNothing);
    expect(find.byKey(const ValueKey('race-live-top-103')), findsOneWidget);
  });

  testWidgets('MyRace link is shown and Live is disabled in manual mode', (
    tester,
  ) async {
    final myClient = MyRaceClient(
      client: MockClient((request) async {
        if (request.url.path == '/events/1654') {
          return http.Response.bytes(
            File('test/fixtures/myrace_event_1654.html').readAsBytesSync(),
            200,
          );
        }
        return http.Response.bytes(
          File('test/fixtures/myrace_1654.clax').readAsBytesSync(),
          200,
        );
      }),
    );
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RaceLiveDialog(
            eventName: 'Event',
            distanceName: 'Boss',
            myRaceClient: myClient,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('race-live-event-input')),
      'https://myrace.info/events/1654',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-connect')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Boss · 34.9 км'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('race-live-contest-1')));
    await tester.pumpAndSettle();

    expect(find.text('MyRace 1654 · Boss · 34.9 км'), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-live-switch')), findsNothing);
    expect(find.byKey(const ValueKey('race-live-screen')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('race-live-bib-input')),
      '101',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('race-live-screen')), findsOneWidget);
    expect(find.text('Номер 101 · место 1'), findsOneWidget);
    final switchWidget = tester.widget<Switch>(
      find.byKey(const ValueKey('race-live-live-switch')),
    );
    expect(switchWidget.onChanged, isNull);
  });

  testWidgets('first-time post-race flow shows event over and opens results', (
    tester,
  ) async {
    final config = _fixture('race_result_config.json');
    config['EventOver'] = true;
    final client = RaceResultClient(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/config')) {
          return _jsonResponse(config);
        }
        return _jsonResponse(_fixture('race_result_list.json'));
      }),
    );
    await pumpDialog(tester, client: client);
    await tester.enterText(
      find.byKey(const ValueKey('race-live-event-input')),
      '432812',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-connect')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('race-live-bib-input')),
      '115',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-refresh')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('race-live-screen')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-live-event-over')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('race-live-results-open')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('race-live-results-open')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.raceLiveResultTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('race-result-status')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-result-chip')), findsOneWidget);
  });

  testWidgets('manual mode does not poll, live mode polls again', (
    tester,
  ) async {
    var listRequests = 0;
    await pumpDialog(
      tester,
      client: boardClient(
        onListRequest: () {
          listRequests++;
        },
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('race-live-event-input')),
      '432812',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-connect')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('race-live-bib-input')),
      '115',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-refresh')));
    await tester.pumpAndSettle();
    expect(listRequests, 1);

    await tester.pump(const Duration(minutes: 1));
    expect(listRequests, 1);

    await tester.tap(find.byKey(const ValueKey('race-live-live-switch')));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(listRequests, 2);

    await tester.pump(const Duration(seconds: 59));
    expect(listRequests, 2);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(listRequests, 3);

    await tester.tap(find.byKey(const ValueKey('race-live-live-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('race-live-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('race-live-screen')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('race-live-close')));
    await tester.pumpAndSettle();
  });

  testWidgets('empty bib keeps input dialog with error', (tester) async {
    await pumpDialog(tester, client: boardClient());
    await tester.enterText(
      find.byKey(const ValueKey('race-live-event-input')),
      '432812',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-connect')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('race-live-bib-input')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('race-live-friends-input')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('race-live-live-switch')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('race-live-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('race-live-screen')), findsNothing);
    expect(find.byKey(const ValueKey('race-live-error')), findsOneWidget);
    expect(find.text(AppStrings.raceLiveNoBib), findsOneWidget);
  });

  testWidgets('lets user choose contest when matching is ambiguous', (
    tester,
  ) async {
    final config = _fixture('race_result_config.json');
    config['contests'] = {'4': 'К40', '6': 'K40'};
    final client = RaceResultClient(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/config')) {
          return _jsonResponse(config);
        }
        return _jsonResponse(_fixture('race_result_list.json'));
      }),
    );
    await pumpDialog(tester, client: client);
    await tester.enterText(
      find.byKey(const ValueKey('race-live-event-input')),
      '432812',
    );
    await tester.tap(find.byKey(const ValueKey('race-live-connect')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.raceLiveContestTitle), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('race-live-contest-4')));
    await tester.pumpAndSettle();
    expect(find.text('RaceResult 432812 · К40'), findsOneWidget);
  });
}
