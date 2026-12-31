import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'src/app/well_spent_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString(
      'assets/fonts/Pretendard-OFL.txt',
    );
    yield LicenseEntryWithLineBreaks(['Pretendard'], license);
  });
  await initializeDateFormatting('ko_KR');

  runApp(const ProviderScope(child: WellSpentApp()));
}
