import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// The app's font ships inside it, so a first launch without internet
/// still looks right.
void main() {
  testWidgets('every Nunito weight loads without internet', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = true);
    await t.runAsync(() => GoogleFonts.pendingFonts([
          for (final w in [
            FontWeight.w400,
            FontWeight.w600,
            FontWeight.w700,
            FontWeight.w800,
            FontWeight.w900,
          ])
            GoogleFonts.nunito(fontWeight: w),
        ]));
    expect(t.takeException(), isNull);
  });
}
