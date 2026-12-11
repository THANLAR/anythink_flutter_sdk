import 'package:anythink_flutter_sdk/anythink_flutter_sdk.dart';

final class ReviewTask {
  const ReviewTask(this.id, this.title, this.completed);

  factory ReviewTask.fromJson(AnythinkJson json) {
    final id = json['id'];
    final title = json['title'];
    final completed = json['completed'];
    if (id is! int || title is! String || completed is! bool) {
      throw const FormatException(
        'Expected id, title and completed on a task.',
      );
    }
    return ReviewTask(id, title, completed);
  }

  static const titleField = AnythinkField<String>('title');
  static const completedField = AnythinkField<bool>('completed');
  static const schema = AnythinkRecordSchema<ReviewTask>(
    'tasks',
    decode: ReviewTask.fromJson,
  );

  final int id;
  final String title;
  final bool completed;
}
