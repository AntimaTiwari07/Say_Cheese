class SettingsModel {
  final int timerSeconds;
  final int burstCount;
  /// Gap (seconds) between consecutive shots in a multi-photo capture
  /// sequence (e.g. a voice command like "click my 5 photos"). 0 means
  /// back-to-back, limited only by how fast the camera can shoot.
  final int burstIntervalSeconds;
  final bool mirrorSelfie;
  final bool saveOriginalBeforeEnhance;
  final bool soundEnabled;
  final bool hapticsEnabled;
  final bool voiceWakeEnabled;
  final String wakeWord;
  final String backendHost;
  final int backendPort;

  const SettingsModel({
    this.timerSeconds = 3,
    this.burstCount = 1,
    this.burstIntervalSeconds = 2,
    this.mirrorSelfie = true,
    this.saveOriginalBeforeEnhance = true,
    this.soundEnabled = true,
    this.hapticsEnabled = true,
    this.voiceWakeEnabled = true,
    this.wakeWord = 'cheese',
    this.backendHost = '192.168.1.10',
    this.backendPort = 8000,
  });

  SettingsModel copyWith({
    int? timerSeconds,
    int? burstCount,
    int? burstIntervalSeconds,
    bool? mirrorSelfie,
    bool? saveOriginalBeforeEnhance,
    bool? soundEnabled,
    bool? hapticsEnabled,
    bool? voiceWakeEnabled,
    String? wakeWord,
    String? backendHost,
    int? backendPort,
  }) {
    return SettingsModel(
      timerSeconds: timerSeconds ?? this.timerSeconds,
      burstCount: burstCount ?? this.burstCount,
      burstIntervalSeconds: burstIntervalSeconds ?? this.burstIntervalSeconds,
      mirrorSelfie: mirrorSelfie ?? this.mirrorSelfie,
      saveOriginalBeforeEnhance: saveOriginalBeforeEnhance ?? this.saveOriginalBeforeEnhance,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      voiceWakeEnabled: voiceWakeEnabled ?? this.voiceWakeEnabled,
      wakeWord: wakeWord ?? this.wakeWord,
      backendHost: backendHost ?? this.backendHost,
      backendPort: backendPort ?? this.backendPort,
    );
  }

  Map<String, dynamic> toJson() => {
        'timerSeconds': timerSeconds,
        'burstCount': burstCount,
        'burstIntervalSeconds': burstIntervalSeconds,
        'mirrorSelfie': mirrorSelfie,
        'saveOriginalBeforeEnhance': saveOriginalBeforeEnhance,
        'soundEnabled': soundEnabled,
        'hapticsEnabled': hapticsEnabled,
        'voiceWakeEnabled': voiceWakeEnabled,
        'wakeWord': wakeWord,
        'backendHost': backendHost,
        'backendPort': backendPort,
      };

  factory SettingsModel.fromJson(Map<String, dynamic> json) => SettingsModel(
        timerSeconds: json['timerSeconds'] ?? 3,
        burstCount: json['burstCount'] ?? 1,
        burstIntervalSeconds: json['burstIntervalSeconds'] ?? 2,
        mirrorSelfie: json['mirrorSelfie'] ?? true,
        saveOriginalBeforeEnhance: json['saveOriginalBeforeEnhance'] ?? true,
        soundEnabled: json['soundEnabled'] ?? true,
        hapticsEnabled: json['hapticsEnabled'] ?? true,
        voiceWakeEnabled: json['voiceWakeEnabled'] ?? true,
        wakeWord: json['wakeWord'] ?? 'cheese',
        backendHost: json['backendHost'] ?? '192.168.1.10',
        backendPort: json['backendPort'] ?? 8000,
      );
}
