import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseStorageService {
  SupabaseStorageService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;
  SupabaseClient get supabase => _client ?? Supabase.instance.client;

  Future<String?> uploadImage({
    required Uint8List bytes,
    required String filename,
    required String bucket,
    String folder = '',
  }) async {
    try {
      final extension =
          RegExp(r'\.([a-zA-Z0-9]{1,10})$').firstMatch(filename)?.group(1) ??
          'jpg';
      final objectName =
          '${DateTime.now().microsecondsSinceEpoch}.${extension.toLowerCase()}';
      final path = folder.isEmpty ? objectName : '$folder/$objectName';
      final storage = supabase.storage.from(bucket);
      await storage.uploadBinary(
        path,
        bytes,
        fileOptions: const FileOptions(cacheControl: '3600', upsert: false),
      );
      return storage.getPublicUrl(path);
    } catch (_) {
      return null;
    }
  }

  Future<bool> deleteImage({
    required String bucket,
    required String path,
  }) async {
    try {
      await supabase.storage.from(bucket).remove([path]);
      return true;
    } catch (e) {
      return false;
    }
  }
}
