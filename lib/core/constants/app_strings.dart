class AppStrings {
  AppStrings._();

  static const String appTitle = 'SakaySaan';
  static const String noDataYet = 'No data yet';
  static const String sampleDataBanner = 'Sample data - not real';
  static const String noFareData = 'No fare data for this trip';
  static const String noTravelTimeData = 'No travel time data';

  static String textOrNoData(String? value) {
    if (value == null || value.trim().isEmpty) {
      return noDataYet;
    }
    return value;
  }

  static String formatFare(double? amount) {
    if (amount == null) return noDataYet;
    return '₱${amount.toStringAsFixed(2)}';
  }

  static String formatCoordinates(double? latitude, double? longitude) {
    if (latitude == null || longitude == null) {
      return noDataYet;
    }
    return '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
  }

  static String formatDurationMinutes(double minutes) {
    if (minutes < 1) {
      return '< 1 min';
    }
    final rounded = minutes.round();
    if (rounded < 60) {
      return '$rounded min';
    }
    final hours = rounded ~/ 60;
    final remMinutes = rounded % 60;
    if (remMinutes == 0) {
      return '$hours hr';
    }
    return '$hours hr $remMinutes min';
  }
}
