import 'package:dio/dio.dart';
import '../models/sync_task.dart';

class SyncApiService {
  static const String _baseUrl = 'https://jsonplaceholder.typicode.com';

  final Dio _dio;

  SyncApiService() : _dio = Dio(BaseOptions(
    baseUrl: _baseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
  ));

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
