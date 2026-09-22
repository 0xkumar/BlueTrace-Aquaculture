/// Accept Indian 10-digit mobiles or international numbers with a country code.
/// Never strip letters: doing so could turn invalid input into a different number.
String normalizeMobile(String value) {
  final phone = value.trim().replaceAll(RegExp(r'[\s()-]'), '');
  if (RegExp(r'^[6-9][0-9]{9}$').hasMatch(phone)) return '+91$phone';
  if (!RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(phone)) {
    throw const FormatException(
      'Enter a valid mobile number, for example +91 9912744675.',
    );
  }
  if (phone.startsWith('+91') &&
      !RegExp(r'^\+91[6-9][0-9]{9}$').hasMatch(phone)) {
    throw const FormatException('Enter a valid 10-digit Indian mobile number.');
  }
  return phone;
}
