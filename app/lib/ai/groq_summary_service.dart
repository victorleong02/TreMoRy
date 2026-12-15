
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'summary_service.dart';

class GroqSummaryService implements SummaryService {
  static const String _apiKey =
      String.fromEnvironment('GROQ_API_KEY');

  static const String _endpoint =
      'https://api.groq.com/openai/v1/chat/completions';

  static const String _model =
      'openai/gpt-oss-20b';

  @override
  Future<String> summarise({
    required String prompt,
  }) async {
    if (_apiKey.isEmpty) {
      throw Exception(
        'GROQ_API_KEY is missing. Please configure the API key.',
      );
    }

    final response = await http
        .post(
          Uri.parse(_endpoint),
          headers: {
            'Authorization': 'Bearer $_apiKey',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': _model,
            'messages': [
              {
                'role': 'system',
                'content':
                    'You explain tremor monitoring measurements '
                    'in simple, neutral language. Do not diagnose '
                    'or grade a medical condition. Only describe '
                    'the supplied measurements. Do not invent values. '
                    'Keep the summary short, complete and factual. '
                    'Use simple English and finish every section. '
                    'Do not stop in the middle of a sentence.',
              },
              {
                'role': 'user',
                'content': prompt,
              },
            ],
            'max_completion_tokens': 800,
            'temperature': 0.2,
          }),
        )
        .timeout(const Duration(seconds: 45));

    if (response.statusCode != 200) {
      throw Exception(
        'Groq API error (${response.statusCode}): ${response.body}',
      );
    }

    final data = jsonDecode(response.body);
    final content =
        data['choices'][0]['message']['content'];

    if (content is! String || content.trim().isEmpty) {
      throw Exception('The AI returned an empty summary.');
    }

    return content.trim();
  }
}
