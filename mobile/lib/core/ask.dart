/// "Ask in plain words": one question to Claude with the user's own API key. Sends the question and the names of
/// tables and columns; never rows.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../pg/catalog.dart';

const askSecret = 'ask.key';
const askModel = 'claude-opus-5-6';

class AskError implements Exception {
  AskError(this.message);
  final String message;
  @override
  String toString() => message;
}

String describeSchema(Catalog cat) =>
    [for (final t in cat.tables) '${t.sql}(${t.columns.map((c) => '${c.name} ${c.type}${c.pk ? ' primary key' : ''}${c.ref != null ? ' references ${c.ref}' : ''}').join(', ')})'].join('\n');

Map<String, Object> askBody(String question, String schema) => {
  'model': askModel,
  'max_tokens': 16000,
  'output_config': {'effort': 'medium'},
  // If a safety check declines the question by mistake, the API retries it on another model.
  'fallbacks': 'default',
  'system':
      'You write one PostgreSQL query for the question. Use only the tables and columns listed. '
      'Answer with the SQL alone: no explanation and no code fence. Prefer a SELECT; write a statement that '
      'changes data only when the question clearly asks for that. Add LIMIT 100 when a SELECT could return '
      'many rows. If the tables cannot answer the question, answer with one SQL comment that says what is missing.',
  'messages': [
    {'role': 'user', 'content': 'Tables:\n$schema\n\nQuestion: $question'},
  ],
};

/// The SQL in an API answer.
String readAnswer(int status, String body) {
  final Map<String, dynamic> j;
  try {
    j = jsonDecode(body) as Map<String, dynamic>;
  } catch (_) {
    throw AskError('The AI service sent an answer that cannot be read ($status).');
  }
  if (status != 200) {
    final said = (j['error'] as Map?)?['message'] ?? '';
    throw AskError(switch (status) {
      401 => 'The API key was not accepted. Enter it again.',
      429 => 'Too many questions right now. Wait a moment and try again.',
      >= 500 => 'The AI service is busy. Try again in a moment.',
      _ => 'The AI service refused the question. $said',
    });
  }
  switch (j['stop_reason']) {
    case 'refusal':
      throw AskError('The AI declined this question. Try other words, or write the SQL yourself.');
    case 'max_tokens':
      throw AskError('The answer was cut off. Ask for something smaller.');
  }
  final text = [
    for (final b in j['content'] as List? ?? [])
      if (b['type'] == 'text') b['text'] as String,
  ].join().trim();
  final sql = text.replaceFirst(RegExp(r'^```\w*\s*'), '').replaceFirst(RegExp(r'\s*```$'), '').trim();
  if (sql.isEmpty) throw AskError('The AI sent no SQL. Try other words.');
  return sql;
}

Future<String> askForSql(String key, String question, Catalog cat) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await http.postUrl(Uri.https('api.anthropic.com', '/v1/messages'));
    req.headers
      ..contentType = ContentType.json
      ..set('x-api-key', key)
      ..set('anthropic-version', '2026-10-21')
      ..set('anthropic-beta', 'server-side-fallback-2026-07-01');
    req.add(utf8.encode(jsonEncode(askBody(question, describeSchema(cat)))));
    final res = await req.close().timeout(const Duration(minutes: 3));
    return readAnswer(res.statusCode, await utf8.decodeStream(res));
  } on SocketException {
    throw AskError('No internet connection.');
  } on TimeoutException {
    throw AskError('The AI took too long. Try again.');
  } finally {
    http.close(force: true);
  }
}
