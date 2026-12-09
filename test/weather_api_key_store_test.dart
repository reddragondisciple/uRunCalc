import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/features/pace/weather_settings_store.dart';

class _MemorySecureStorage implements SecureKeyStorage {
  _MemorySecureStorage([Map<String, String>? values])
    : values = values ?? <String, String>{};

  final Map<String, String> values;
  bool failRead = false;
  bool failWrite = false;
  bool failDelete = false;

  @override
  Future<String?> read(String key) async {
    if (failRead) throw StateError('read failed');
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (failWrite) throw StateError('write failed');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    if (failDelete) throw StateError('delete failed');
    values.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('key is stored only in the secure storage', () async {
    final secure = _MemorySecureStorage();
    final store = WeatherApiKeyStore(storage: secure);

    expect(await store.read(), isNull);
    expect(await store.save('  secret  '), isTrue);
    expect(secure.values['visual_crossing_api_key_v1'], 'secret');
    expect(await store.read(), 'secret');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('visual_crossing_api_key_v1'), isNull);

    expect(await store.clear(), isTrue);
    expect(await store.read(), isNull);
  });

  test('legacy key moves from SharedPreferences on first read', () async {
    SharedPreferences.setMockInitialValues({
      'visual_crossing_api_key_v1': 'legacy',
    });
    final secure = _MemorySecureStorage();
    final store = WeatherApiKeyStore(storage: secure);

    expect(await store.read(), 'legacy');
    expect(secure.values['visual_crossing_api_key_v1'], 'legacy');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('visual_crossing_api_key_v1'), isNull);
  });

  test('secure value wins over a stale legacy key', () async {
    SharedPreferences.setMockInitialValues({
      'visual_crossing_api_key_v1': 'old',
    });
    final secure = _MemorySecureStorage({
      'visual_crossing_api_key_v1': 'secure',
    });
    final store = WeatherApiKeyStore(storage: secure);

    expect(await store.read(), 'secure');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('visual_crossing_api_key_v1'), isNull);
  });

  test('failed secure read falls back to the legacy key', () async {
    SharedPreferences.setMockInitialValues({
      'visual_crossing_api_key_v1': 'legacy',
    });
    final secure = _MemorySecureStorage()
      ..failRead = true
      ..failWrite = true;
    final store = WeatherApiKeyStore(storage: secure);

    expect(await store.read(), 'legacy');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('visual_crossing_api_key_v1'), 'legacy');
  });

  test('failed save is reported and does not write plaintext', () async {
    final secure = _MemorySecureStorage()..failWrite = true;
    final store = WeatherApiKeyStore(storage: secure);

    expect(await store.save('secret'), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('visual_crossing_api_key_v1'), isNull);
  });

  test('failed delete is reported', () async {
    final secure = _MemorySecureStorage({
      'visual_crossing_api_key_v1': 'secret',
    })..failDelete = true;
    final store = WeatherApiKeyStore(storage: secure);

    expect(await store.clear(), isFalse);
    expect(secure.values['visual_crossing_api_key_v1'], 'secret');
  });

  test('meteoblue key uses its own secure slot', () async {
    final secure = _MemorySecureStorage();
    final visualCrossing = WeatherApiKeyStore(storage: secure);
    final meteoblue = WeatherApiKeyStore(
      storageKey: WeatherApiKeyStore.meteoblueStorageKey,
      storage: secure,
    );

    expect(await visualCrossing.save('vc'), isTrue);
    expect(await meteoblue.save('mb'), isTrue);
    expect(await visualCrossing.read(), 'vc');
    expect(await meteoblue.read(), 'mb');
  });
}
