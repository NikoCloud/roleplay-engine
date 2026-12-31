import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';

/// Windows' CREDENTIALW.
final class _Credential extends Struct {
  @Uint32()
  external int flags;
  @Uint32()
  external int type;
  external Pointer<Utf16> targetName;
  external Pointer<Utf16> comment;
  @Uint64()
  external int lastWritten;
  @Uint32()
  external int blobSize;
  external Pointer<Uint8> blob;
  @Uint32()
  external int persist;
  @Uint32()
  external int attributeCount;
  external Pointer<Void> attributes;
  external Pointer<Utf16> targetAlias;
  external Pointer<Utf16> userName;
}

const _generic = 1;
const _thisComputer = 2;

final _windows = DynamicLibrary.open('advapi32.dll');
final _write = _windows
    .lookupFunction<
      Int32 Function(Pointer<_Credential>, Uint32),
      int Function(Pointer<_Credential>, int)
    >('CredWriteW');
final _read = _windows
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Uint32,
        Uint32,
        Pointer<Pointer<_Credential>>,
      ),
      int Function(Pointer<Utf16>, int, int, Pointer<Pointer<_Credential>>)
    >('CredReadW');
final _delete = _windows
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Uint32, Uint32),
      int Function(Pointer<Utf16>, int, int)
    >('CredDeleteW');
final _free = _windows
    .lookupFunction<
      Void Function(Pointer<_Credential>),
      void Function(Pointer<_Credential>)
    >('CredFree');

class FlutterSecureStorageWindows extends FlutterSecureStoragePlatform {
  static void registerWith() =>
      FlutterSecureStoragePlatform.instance = FlutterSecureStorageWindows();

  static String _nameOf(String key) => 'Roleplay Engine/$key';

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async => using((arena) {
    final bytes = utf8.encode(value);
    final blob = arena<Uint8>(bytes.length + 1);
    blob.asTypedList(bytes.length).setAll(0, bytes);
    final credential = arena<_Credential>();
    credential.ref
      ..type = _generic
      ..targetName = _nameOf(key).toNativeUtf16(allocator: arena)
      ..blobSize = bytes.length
      ..blob = blob
      ..persist = _thisComputer;
    if (_write(credential, 0) == 0) {
      throw Exception("Windows Credential Manager didn't save it.");
    }
  });

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async => using((arena) {
    final found = arena<Pointer<_Credential>>();
    final name = _nameOf(key).toNativeUtf16(allocator: arena);
    if (_read(name, _generic, 0, found) == 0) return null;
    try {
      final credential = found.value.ref;
      return utf8.decode(credential.blob.asTypedList(credential.blobSize));
    } finally {
      _free(found.value);
    }
  });

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => await read(key: key, options: options) != null;

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async => using((arena) {
    _delete(_nameOf(key).toNativeUtf16(allocator: arena), _generic, 0);
  });

  @override
  Future<Map<String, String>> readAll({required Map<String, String> options}) =>
      throw UnsupportedError('The app only reads by name.');

  @override
  Future<void> deleteAll({required Map<String, String> options}) =>
      throw UnsupportedError('The app only deletes by name.');
}
