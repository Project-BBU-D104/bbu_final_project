import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:frontend/services/supabase_storage_service.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

class ImageUploadController extends GetxController {
  ImageUploadController({SupabaseStorageService? storage})
    : storage = storage ?? SupabaseStorageService();

  final picker = ImagePicker();
  final SupabaseStorageService storage;
  final previewBytes = Rxn<Uint8List>();
  final imageUrl = ''.obs;
  final loading = false.obs;
  final uploadFailed = false.obs;

  Future<XFile?> pickImage() async {
    if (kIsWeb || Platform.isAndroid || Platform.isIOS) {
      // Compress on pick: full-size originals took minutes to upload and load.
      return picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1280,
        imageQuality: 80,
      );
    }

    final files = await FilePicker.pickFiles(type: FileType.image);
    return files.isEmpty ? null : files.single.xFile;
  }

  void clearImage() {
    previewBytes.value = null;
    imageUrl.value = '';
    uploadFailed.value = false;
  }

  Future<String?> uploadImage({
    required String bucket,
    String folder = '',
  }) async {
    if (loading.value) return null;

    loading.value = true;
    uploadFailed.value = false;

    try {
      final picked = await pickImage();
      if (picked == null) return null;

      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        uploadFailed.value = true;
        return null;
      }

      final url = await storage.uploadImage(
        bytes: bytes,
        filename: picked.name,
        bucket: bucket,
        folder: folder,
      );
      if (url == null) {
        uploadFailed.value = true;
        return null;
      }

      previewBytes.value = bytes;
      imageUrl.value = url;
      return url;
    } catch (_) {
      uploadFailed.value = true;
      return null;
    } finally {
      loading.value = false;
    }
  }
}
