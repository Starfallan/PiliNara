class AnchorInfo {
  String nickName;
  String? avatar;

  AnchorInfo({
    required this.nickName,
    this.avatar,
  });

  factory AnchorInfo.fromJson(Map<String, dynamic> json) => AnchorInfo(
    nickName: json['nick_name'],
    avatar: json['avatar'] as String?,
  );
}
