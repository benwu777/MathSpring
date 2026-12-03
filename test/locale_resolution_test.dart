import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mathspring/main.dart';

Locale resolve(Locale device) =>
    AppStrings.resolveLocale(device, AppStrings.supportedLocales);

void main() {
  group('Chinese script decides Simplified vs Traditional before region', () {
    test('Simplified Chinese phone with US region gets Simplified', () {
      expect(
        resolve(const Locale.fromSubtags(
            languageCode: 'zh', scriptCode: 'Hans', countryCode: 'US')),
        const Locale('zh', 'CN'),
      );
    });

    test('Simplified Chinese phone with Malaysia region gets Simplified', () {
      expect(
        resolve(const Locale.fromSubtags(
            languageCode: 'zh', scriptCode: 'Hans', countryCode: 'MY')),
        const Locale('zh', 'CN'),
      );
    });

    test('Traditional Chinese phone with mainland region gets Traditional', () {
      expect(
        resolve(const Locale.fromSubtags(
            languageCode: 'zh', scriptCode: 'Hant', countryCode: 'CN')),
        const Locale('zh', 'TW'),
      );
    });
  });

  group('without a script, region still decides', () {
    test('zh-CN gets Simplified', () {
      expect(resolve(const Locale('zh', 'CN')), const Locale('zh', 'CN'));
    });

    test('zh-SG gets Simplified', () {
      expect(resolve(const Locale('zh', 'SG')), const Locale('zh', 'CN'));
    });

    test('zh-HK gets Traditional', () {
      expect(resolve(const Locale('zh', 'HK')), const Locale('zh', 'TW'));
    });
  });
}
