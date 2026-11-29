import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/image_upload_controller.dart';
import 'package:frontend/services/supabase_storage_service.dart';
import 'package:frontend/widget/image_upload_widget.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNg'
  'YPj/HwADAgH/5ncLrgAAAABJRU5ErkJggg==',
);
final replacementBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNg'
  '+M/wHwAEAQH/cetH5QAAAABJRU5ErkJggg==',
);
const firstUrl = 'https://cdn.example/products/first.png';
const replacementUrl = 'https://cdn.example/products/replacement.png';
const failureMessage = 'Could not upload image. Please try again.';
final uploadButton = find.widgetWithText(ElevatedButton, 'Upload Image');

class _MemoryFile extends XFile {
  _MemoryFile(this.bytes) : super.fromData(bytes, name: 'product.PNG');

  final Uint8List bytes;

  @override
  Future<Uint8List> readAsBytes() async => bytes;
}

class _ScriptedUpload extends ImageUploadController {
  _ScriptedUpload(SupabaseStorageService storage, this.selections)
    : super(storage: storage);

  final List<XFile?> selections;

  @override
  Future<XFile?> pickImage() async => selections.removeAt(0);
}

class _ScriptedStorage extends SupabaseStorageService {
  _ScriptedStorage(this.responses);

  final List<Future<String?>> responses;
  int calls = 0;

  @override
  Future<String?> uploadImage({
    required Uint8List bytes,
    required String filename,
    required String bucket,
    String folder = '',
  }) {
    calls++;
    return responses.removeAt(0);
  }
}

Future<List<String>> mountUploader(
  WidgetTester tester,
  ImageUploadController controller,
) async {
  final urls = <String>[];
  Get.put<ImageUploadController>(controller);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ImageUploadWidget(
          bucket: 'product',
          folder: 'products',
          onUploaded: urls.add,
        ),
      ),
    ),
  );
  return urls;
}

Future<void> tapUpload(WidgetTester tester) async {
  await tester.tap(uploadButton);
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  test('uploads PNG bytes without a local path', () async {
    http.Request? request;
    final transport = MockClient((incoming) async {
      request = incoming;
      return http.Response(
        '{"Key":"product/products/image.png"}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final client = SupabaseClient(
      'https://storage.example',
      'test-key',
      httpClient: transport,
    );
    addTearDown(client.dispose);
    final controller = _ScriptedUpload(SupabaseStorageService(client: client), [
      XFile.fromData(pngBytes, name: 'product.PNG', path: 'product.PNG'),
    ]);

    final url = await controller.uploadImage(
      bucket: 'product',
      folder: 'products',
    );

    expect(request, isNotNull);
    final path = request!.url.path;
    expect(path, startsWith('/storage/v1/object/product/products/'));
    expect(path, endsWith('.png'));
    final body = latin1.decode(request!.bodyBytes);
    final boundary = body.substring(0, body.indexOf('\r\n'));
    final filePart = body
        .split('$boundary\r\n')
        .singleWhere((part) => part.contains('filename='));
    final contentStart = filePart.indexOf('\r\n\r\n') + 4;
    final contentEnd = filePart.indexOf('\r\n$boundary--', contentStart);
    expect(filePart, contains('content-type: image/png'));
    expect(
      latin1.encode(filePart.substring(contentStart, contentEnd)),
      pngBytes,
    );
    expect(
      url,
      'https://storage.example/storage/v1/object/public/product/'
      'products/${path.split('/').last}',
    );
  });

  testWidgets('cancelling a second selection preserves the first', (
    tester,
  ) async {
    final storage = _ScriptedStorage([Future.value(firstUrl)]);
    final controller = _ScriptedUpload(storage, [_MemoryFile(pngBytes), null]);
    final urls = await mountUploader(tester, controller);

    await tapUpload(tester);
    expect(find.byType(Image), findsOneWidget);
    await tapUpload(tester);

    expect(storage.calls, 1);
    expect(urls, [firstUrl]);
    expect(controller.previewBytes.value, orderedEquals(pngBytes));
    expect(find.byType(Image), findsOneWidget);
    expect(find.text(failureMessage), findsNothing);
  });

  testWidgets(
    'a rejected replacement preserves the preview and permits retry',
    (tester) async {
      final storage = _ScriptedStorage([
        Future.value(firstUrl),
        Future.value(null),
        Future.value(replacementUrl),
      ]);
      final controller = _ScriptedUpload(storage, [
        _MemoryFile(pngBytes),
        _MemoryFile(replacementBytes),
        _MemoryFile(replacementBytes),
      ]);
      final urls = await mountUploader(tester, controller);

      await tapUpload(tester);
      final originalPreview = controller.previewBytes.value;
      await tapUpload(tester);

      expect(find.text(failureMessage), findsOneWidget);
      expect(urls, [firstUrl]);
      expect(controller.previewBytes.value, same(originalPreview));
      expect(controller.previewBytes.value, orderedEquals(pngBytes));

      await tapUpload(tester);

      expect(urls, [firstUrl, replacementUrl]);
      expect(controller.previewBytes.value, orderedEquals(replacementBytes));
      expect(find.text(failureMessage), findsNothing);
    },
  );

  testWidgets('upload action is disabled while storage is pending', (
    tester,
  ) async {
    final gate = Completer<String?>();
    final storage = _ScriptedStorage([gate.future]);
    final urls = await mountUploader(
      tester,
      _ScriptedUpload(storage, [_MemoryFile(pngBytes)]),
    );

    await tapUpload(tester);

    expect(storage.calls, 1);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNull,
    );
    expect(urls, isEmpty);

    gate.complete(firstUrl);
    await tester.pumpAndSettle();
    expect(tester.widget<ElevatedButton>(uploadButton).onPressed, isNotNull);
    expect(urls, [firstUrl]);
  });
}
