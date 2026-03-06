import 'dart:io';
import 'package:dio/dio.dart';
import '../models/sync_task.dart';

class SyncApiService {
  static const String _baseUrl = 'https://jsonplaceholder.typicode.com';
  static const String _uploadUrl = 'https://httpbin.org';

  final Dio _dio;
  final Dio _uploadDio;

  SyncApiService()
      : _dio = Dio(BaseOptions(
          baseUrl: _baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        )),
        _uploadDio = Dio(BaseOptions(
          baseUrl: _uploadUrl,
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ));

  Future<void> uploadFile(SyncTask task) async {
    if (task.filePath == null) {
      throw Exception('No file path provided for upload');
    }

    final file = File(task.filePath!);
    if (!await file.exists()) {
      throw Exception('File does not exist: ${task.filePath}');
    }

    final fileName = task.filePath!.split('/').last;
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(
        task.filePath!,
        filename: fileName,
      ),
      'taskId': task.id,
      'taskName': task.name,
    });

    final response = await _uploadDio.post('/post', data: formData);

    if (response.statusCode != 200) {
      throw Exception('Failed to upload file: ${response.statusCode}');
    }
  }

  Future<void> submitTask(SyncTask task) async {
    final response = await _dio.put(
      '/posts/1',
      data: {
        'id': task.id,
        'name': task.name,
        'status': task.status.name,
      },
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to submit task: ${response.statusCode}');
    }
  }
}
