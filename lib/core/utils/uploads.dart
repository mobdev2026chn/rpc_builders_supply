import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart' as fp;
import 'package:image_picker/image_picker.dart';

/// A file chosen on the device, ready to send as multipart form data — the
/// web panel uploads with `FormData` to multer (memory storage), which accepts
/// images, PDF, Word, Excel, CSV, text, archives and video up to 50 MB.
class PickedUpload {
  PickedUpload(this.file, {String? name}) : name = name ?? file.name;

  final XFile file;
  final String name;

  String get extension {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  bool get isImage => const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'avif', 'heic'}.contains(extension);

  String? get path => file.path.isEmpty ? null : file.path;

  Future<int> length() => file.length();

  Future<MultipartFile> toMultipart() async => MultipartFile.fromBytes(
        await file.readAsBytes(),
        filename: name,
        contentType: DioMediaType.parse(mimeTypeFor(extension)),
      );
}

const _mime = <String, String>{
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'gif': 'image/gif',
  'bmp': 'image/bmp',
  'avif': 'image/avif',
  'heic': 'image/jpeg',
  'svg': 'image/svg+xml',
  'pdf': 'application/pdf',
  'doc': 'application/msword',
  'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'csv': 'text/csv',
  'txt': 'text/plain',
  'zip': 'application/zip',
  'mp4': 'video/mp4',
  'mov': 'video/quicktime',
  'webm': 'video/webm',
};

String mimeTypeFor(String extension) => _mime[extension.toLowerCase()] ?? 'application/octet-stream';

/// Picks one or more photos from the gallery (or the camera with [camera]).
/// Returns an empty list when the user cancels.
Future<List<PickedUpload>> pickImages({bool multiple = false, bool camera = false}) async {
  final picker = ImagePicker();
  if (camera) {
    final shot = await picker.pickImage(source: ImageSource.camera, imageQuality: 85, maxWidth: 2400);
    return shot == null ? const [] : [PickedUpload(shot)];
  }
  if (multiple) {
    final files = await picker.pickMultiImage(imageQuality: 85, maxWidth: 2400);
    return files.map(PickedUpload.new).toList();
  }
  final file = await picker.pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 2400);
  return file == null ? const [] : [PickedUpload(file)];
}

/// Picks documents (PDF, Word, Excel, images…) from device storage.
/// [extensions] limits the choice, e.g. `['pdf', 'jpg', 'png']`.
Future<List<PickedUpload>> pickDocuments({bool multiple = false, List<String>? extensions}) async {
  final files = await fp.FilePicker.pickFiles(
    type: extensions == null ? fp.FileType.any : fp.FileType.custom,
    allowedExtensions: extensions,
  );
  final picked = files.map((f) => PickedUpload(f.xFile, name: f.name)).toList();
  return multiple ? picked : picked.take(1).toList();
}

/// Builds multipart form data the way the web panel does: scalar fields as
/// text, maps / lists as JSON strings, and each file list under its field name
/// (repeated for multiple files, e.g. `images`).
Future<FormData> buildFormData(
  Map<String, dynamic> fields, {
  Map<String, List<PickedUpload>> files = const {},
}) async {
  final form = FormData();
  fields.forEach((key, value) {
    if (value == null) return;
    final text = value is Map || value is List ? jsonEncode(value) : value.toString();
    form.fields.add(MapEntry(key, text));
  });
  for (final entry in files.entries) {
    for (final f in entry.value) {
      form.files.add(MapEntry(entry.key, await f.toMultipart()));
    }
  }
  return form;
}
