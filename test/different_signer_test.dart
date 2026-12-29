import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/components/different_signer_dialog.dart';
import 'package:obtainium/utils/signing_cert_utils.dart';

void main() {
  test('only known signers with nothing in common differ', () {
    expect(signersDiffer({'a'}, {'b'}), isTrue);
    expect(signersDiffer({'a'}, {'a'}), isFalse);
    // A rotated app keeps its old key in its history.
    expect(signersDiffer({'b'}, {'a', 'b'}), isFalse);
    expect(signersDiffer({}, {'b'}), isFalse);
    expect(signersDiffer({'a'}, {}), isFalse);
  });

  test('a release without listed signers is never held back', () async {
    expect(await releaseSignerDiffers('com.example', {}), isFalse);
    expect(
      await releaseSignerDiffers('com.example', {sourceSignersKey: 'bad'}),
      isFalse,
    );
  });

  for (final (label, result) in [('tryAnyway', true), ('dontInstall', false)]) {
    testWidgets('the dialog returns $result for $label', (tester) async {
      bool? answer;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await showDialog<bool>(
                context: context,
                builder: (_) => const DifferentSignerDialog(appName: 'Thor'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(answer, result);
    });
  }
}
