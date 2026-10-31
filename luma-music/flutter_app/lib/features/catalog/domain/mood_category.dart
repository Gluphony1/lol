class MoodCategory {
  const MoodCategory({
    required this.id,
    required this.title,
    required this.group,
  });

  final String id;
  final String title;
  final String group;

  factory MoodCategory.fromJson(Map<String, dynamic> json) => MoodCategory(
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    group: '${json['group'] ?? ''}',
  );
}
