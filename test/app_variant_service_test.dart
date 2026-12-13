import 'package:android_package_manager/android_package_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/services/app_variant_service.dart';
import 'package:obtainium/utils/app_constants.dart';

class _FakePackageManager implements AndroidPackageManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const shizuku = InstalledVariant(
    packageName: AppConstants.shizukuStockId,
    label: 'Shizuku',
    versionName: '13.6.0',
  );

  VariantAction decide({
    bool exact = false,
    List<InstalledVariant> variants = const [shizuku],
    String? remembered,
    bool askEnabled = true,
    bool hasContext = true,
  }) => AppVariantService.decide(
    apkPackageInstalled: exact,
    installedVariants: variants,
    rememberedChoice: remembered,
    askEnabled: askEnabled,
    hasContext: hasContext,
  );

  group('decide', () {
    test('the exact package installed is a normal update', () {
      expect(decide(exact: true), VariantAction.install);
    });

    test('nothing else installed is a normal install', () {
      expect(decide(variants: const []), VariantAction.install);
    });

    test('only another build installed asks', () {
      expect(decide(), VariantAction.ask);
    });

    test('remembered "keep both" installs without asking', () {
      expect(
        decide(remembered: AppVariantService.keepBothValue),
        VariantAction.install,
      );
    });

    test('turning the setting off installs without asking', () {
      expect(decide(askEnabled: false), VariantAction.install);
    });

    test('no one to ask holds instead of adding a second app', () {
      expect(decide(hasContext: false), VariantAction.hold);
    });

    test('a remembered choice still applies in the background', () {
      expect(
        decide(hasContext: false, remembered: AppVariantService.keepBothValue),
        VariantAction.install,
      );
    });
  });

  group('candidateVariants', () {
    test('Shizuku+ and its drop-in build are variants of each other', () {
      expect(
        AppVariantService.candidateVariants(AppConstants.shizukuPlusId),
        contains(AppConstants.shizukuStockId),
      );
      expect(
        AppVariantService.candidateVariants(AppConstants.shizukuStockId),
        contains(AppConstants.shizukuPlusId),
      );
    });

    test('Dhizuku is a separate app, not a Shizuku build', () {
      expect(
        AppVariantService.candidateVariants(AppConstants.shizukuPlusId),
        isNot(contains(AppConstants.dhizukuId)),
      );
      expect(
        AppVariantService.candidateVariants(AppConstants.dhizukuId),
        isEmpty,
      );
    });

    test('suffix builds both ways, never the package itself', () {
      final v = AppVariantService.candidateVariants('org.example.app.fdroid');
      expect(v, contains('org.example.app'));
      expect(v, contains('org.example.app.fdroid.debug'));
      expect(v, isNot(contains('org.example.app.fdroid')));
    });
  });

  group('native batched package queries', () {
    const channel = MethodChannel('dev.thejaustin.obtainiumplus/native');

    testWidgets(
      'isInstalledExactly and findInstalledVariants use getInstalledPackageInfos',
      (tester) async {
        final queriedBatches = <List<String>>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            if (call.method == 'getInstalledPackageInfos') {
              final args = (call.arguments as Map)['packages'] as List;
              final pkgs = args.cast<String>();
              queriedBatches.add(pkgs);
              return {
                for (final pkg in pkgs)
                  if (pkg == 'com.buge.files' || pkg == 'com.buge.files.debug')
                    pkg: {
                      'label': pkg == 'com.buge.files'
                          ? 'Buge Files'
                          : 'Buge Files Debug',
                      'versionName': '2.60.86',
                    },
              };
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            null,
          ),
        );

        final pm = _FakePackageManager();
        expect(
          await AppVariantService.isInstalledExactly(pm, 'com.buge.files'),
          isTrue,
        );
        expect(
          await AppVariantService.isInstalledExactly(pm, 'com.buge.other'),
          isFalse,
        );

        final variants = await AppVariantService.findInstalledVariants(
          pm,
          'com.buge.files',
        );
        expect(variants.map((v) => v.packageName), ['com.buge.files.debug']);
        expect(variants.first.label, 'Buge Files Debug');
        expect(variants.first.versionName, '2.60.86');
        expect(queriedBatches.length, 3);
      },
    );
  });
}
