import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:jovial_svg/jovial_svg.dart';

/// Read once each, so a flag is there on the first frame of a scrolled row.
final _flags = ScalableImageCache(size: 19);

/// The flag of a launch country, or `EU` for the euro, filling the box its parent gives it. The
/// drawings in `assets/flags` are the country_flags package's; a new launch
/// country brings its own (test/flag_test.dart).
class CountryFlag extends StatelessWidget {
  const CountryFlag(this.code, {super.key});

  final String code;

  @override
  Widget build(BuildContext context) => ScalableImageWidget.fromSISource(
    si: ScalableImageSource.fromSI(
      rootBundle,
      'assets/flags/${code.toLowerCase()}.si',
    ),
    cache: _flags,
    fit: BoxFit.cover,
    onError: (_) => const SizedBox.shrink(),
  );
}
