/// `enum AppLanguage` (Models.swift:5-48). `value` is the Swift rawValue (display name).
enum AppLanguage {
  english('English', 'en-IN', 'EN'),
  hindi('हिन्दी (Hindi)', 'hi-IN', 'हिं'),
  tamil('தமிழ் (Tamil)', 'ta-IN', 'தமி'),
  telugu('తెలుగు (Telugu)', 'te-IN', 'తెలు'),
  bengali('বাংলা (Bengali)', 'bn-IN', 'বাং'),
  marathi('मराठी (Marathi)', 'mr-IN', 'मरा'),
  gujarati('ગુજરાતી (Gujarati)', 'gu-IN', 'ગુજ'),
  kannada('ಕನ್ನಡ (Kannada)', 'kn-IN', 'ಕನ್ನ'),
  malayalam('മലയാളം (Malayalam)', 'ml-IN', 'മല'),
  punjabi('ਪੰਜਾਬੀ (Punjabi)', 'pa-IN', 'ਪੰ');

  const AppLanguage(this.value, this.code, this.shortLabel);

  final String value;
  final String code;
  final String shortLabel;

  static AppLanguage? fromValue(String? v) {
    for (final l in AppLanguage.values) {
      if (l.value == v) return l;
    }
    return null;
  }
}
