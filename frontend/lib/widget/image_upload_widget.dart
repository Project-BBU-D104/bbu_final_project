import 'package:flutter/material.dart';
import 'package:frontend/controllers/image_upload_controller.dart';
import 'package:frontend/widget/app_cached_image.dart';
import 'package:get/get.dart';

class ImageUploadWidget extends StatelessWidget {
  ImageUploadWidget({
    super.key,
    this.imageUrl,
    required this.onUploaded,
    required this.bucket,
    this.folder = "",
    this.enabled = true,
  });

  final String? imageUrl;
  final Function(String url) onUploaded;

  /// Supabase bucket name
  final String bucket;

  /// Optional folder inside bucket
  final String folder;
  final bool enabled;

  final ctr = Get.put(ImageUploadController());

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final preview = ctr.previewBytes.value;
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade300),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            /// IMAGE PREVIEW
            if (preview != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  preview,
                  height: 120,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
                ),
              )
            else if (imageUrl != null && imageUrl!.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),

                child: AppCachedImage(
                  url: imageUrl,
                  height: 120,
                  width: double.infinity,
                  fallbackIcon: Icons.broken_image,
                  fallbackIconSize: 80,
                ),
              )
            else
              const Icon(Icons.image, size: 80),
            const SizedBox(height: 10),

            /// PICK + UPLOAD BUTTON
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: !enabled || ctr.loading.value
                    ? null
                    : () async {
                        final url = await ctr.uploadImage(
                          bucket: bucket,
                          folder: folder,
                        );
                        if (url != null && context.mounted) {
                          onUploaded(url);
                        }
                      },
                icon: ctr.loading.value
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.photo),
                label: Text(
                  ctr.loading.value ? "Uploading..." : "Upload Image".tr,
                ),
              ),
            ),
            if (ctr.uploadFailed.value)
              Semantics(
                liveRegion: true,
                child: Text(
                  'Could not upload image. Please try again.'.tr,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      );
    });
  }
}
