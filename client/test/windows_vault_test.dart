@TestOn('windows')
library;

import 'package:flutter_secure_storage_windows/flutter_secure_storage_windows.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a secret is saved, replaced and deleted', () async {
    final vault = FlutterSecureStorageWindows();
    const key = 'test-only';
    addTearDown(() => vault.delete(key: key, options: {}));
    expect(await vault.read(key: key, options: {}), isNull);
    await vault.write(key: key, value: 'kéy 🔑', options: {});
    expect(await vault.read(key: key, options: {}), 'kéy 🔑');
    await vault.write(key: key, value: 'new', options: {});
    expect(await vault.read(key: key, options: {}), 'new');
    await vault.delete(key: key, options: {});
    expect(await vault.read(key: key, options: {}), isNull);
  });
}
