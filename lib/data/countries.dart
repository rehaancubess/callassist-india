import 'package:phone_numbers_parser/phone_numbers_parser.dart';
import 'package:phone_numbers_parser/metadata.dart';

/// Where someone's own phone number is from, for signing in.
///
/// The app is listed in every App Store and Play country, and the listing
/// tells visitors to India to set it up before they travel — with the number
/// they already have. Sign-in used to be fixed to +91, so they could not get
/// past the first screen.
///
/// Dial codes, trunk prefixes and valid lengths all come from libphonenumber's
/// metadata through phone_numbers_parser. Only the English names below are
/// ours, and `country_sign_in_test.dart` fails if the parser knows a country
/// this list does not name.
class Country {
  const Country(this.iso, this.name);

  final IsoCode iso;
  final String name;

  String get dialCode => metadataByIsoCode[iso]!.countryCode;

  /// Two regional-indicator letters, which every current phone draws as a flag.
  String get flag => String.fromCharCodes(
    iso.name.codeUnits.map((letter) => 0x1F1E6 + letter - 0x41),
  );

  /// The most digits a person could reasonably type, trunk prefix included.
  int get maxDigits {
    final lengths = _textableLengths(iso);
    final prefix = metadataByIsoCode[iso]!.nationalPrefix ?? '';
    return lengths.isEmpty
        ? 15
        : lengths.reduce((a, b) => a > b ? a : b) + prefix.length;
  }

  /// A real-looking mobile number to show as the field's hint.
  String get example {
    final mobile = metadataExamplesByIsoCode[iso]?.mobile ?? '';
    if (mobile.isEmpty) return '';
    return PhoneNumber(isoCode: iso, nsn: mobile).formatNsn();
  }
}

const kIndia = Country(IsoCode.IN, 'India');

/// Every country, India first — most people signing in are there — then the
/// rest by name.
final List<Country> kCountries = [
  kIndia,
  ...(_names.entries
      .where((entry) => entry.key != IsoCode.IN)
      .map((entry) => Country(entry.key, entry.value))
      .toList()
    ..sort((a, b) => _fold(a.name).compareTo(_fold(b.name)))),
];

/// Countries matching what they typed in the picker's search: part of a name,
/// a dial code with or without its plus, or a two-letter code.
List<Country> searchCountries(String query) {
  final wanted = _fold(query.trim());
  if (wanted.isEmpty) return kCountries;
  final digits = wanted.replaceAll('+', '');
  return kCountries.where((country) {
    if (_fold(country.name).contains(wanted)) return true;
    if (country.iso.name.toLowerCase() == wanted) return true;
    return RegExp(r'^\d+$').hasMatch(digits) &&
        country.dialCode.startsWith(digits);
  }).toList();
}

/// The number to send a sign-in code to, or null while what they have typed
/// cannot be a number from [country].
///
/// Checked by length only, never by pattern. The App Review account is
/// Firebase's fictional +91 55555 06258, and libphonenumber says an Indian
/// mobile starts with 6–9: a pattern check would lock the reviewer out.
PhoneNumber? signInNumber(Country country, String typed) {
  final digits = typed.replaceAll(RegExp(r'\D'), '');
  final lengths = _textableLengths(country.iso);
  bool fits(String nsn) => lengths.isEmpty
      ? PhoneNumber(isoCode: country.iso, nsn: nsn).isValidLength()
      : lengths.contains(nsn.length);
  // People type the trunk prefix they dial at home — 07911… in the UK, 098…
  // in India. It is never part of the international number.
  final prefix = metadataByIsoCode[country.iso]!.nationalPrefix;
  if (prefix != null && prefix.isNotEmpty && digits.startsWith(prefix)) {
    final stripped = digits.substring(prefix.length);
    if (fits(stripped)) return PhoneNumber(isoCode: country.iso, nsn: stripped);
  }
  return fits(digits) ? PhoneNumber(isoCode: country.iso, nsn: digits) : null;
}

/// Lengths of numbers that can receive a text: mobiles, landlines, and the
/// general lengths some countries' metadata gives instead. Not toll-free,
/// premium or shared-cost — India's toll-free lengths run 8 to 13 digits,
/// and counting them let a 9-digit number through.
Set<int> _textableLengths(IsoCode iso) {
  final lengths = metadataLenghtsByIsoCode[iso]!;
  return {...lengths.mobile, ...lengths.fixedLine, ...lengths.general};
}

/// Lower case, with the accents in these names flattened, so "Aland" finds
/// Åland and "cote" finds Côte d'Ivoire, and Åland sorts under A.
String _fold(String text) {
  const plain = {
    'å': 'a',
    'ã': 'a',
    'ç': 'c',
    'é': 'e',
    'í': 'i',
    'ô': 'o',
    'ü': 'u',
  };
  return text
      .toLowerCase()
      .split('')
      .map((letter) => plain[letter] ?? letter)
      .join();
}

const Map<IsoCode, String> _names = {
  IsoCode.AC: 'Ascension Island',
  IsoCode.AD: 'Andorra',
  IsoCode.AE: 'United Arab Emirates',
  IsoCode.AF: 'Afghanistan',
  IsoCode.AG: 'Antigua and Barbuda',
  IsoCode.AI: 'Anguilla',
  IsoCode.AL: 'Albania',
  IsoCode.AM: 'Armenia',
  IsoCode.AO: 'Angola',
  IsoCode.AR: 'Argentina',
  IsoCode.AS: 'American Samoa',
  IsoCode.AT: 'Austria',
  IsoCode.AU: 'Australia',
  IsoCode.AW: 'Aruba',
  IsoCode.AX: 'Åland Islands',
  IsoCode.AZ: 'Azerbaijan',
  IsoCode.BA: 'Bosnia and Herzegovina',
  IsoCode.BB: 'Barbados',
  IsoCode.BD: 'Bangladesh',
  IsoCode.BE: 'Belgium',
  IsoCode.BF: 'Burkina Faso',
  IsoCode.BG: 'Bulgaria',
  IsoCode.BH: 'Bahrain',
  IsoCode.BI: 'Burundi',
  IsoCode.BJ: 'Benin',
  IsoCode.BL: 'Saint Barthélemy',
  IsoCode.BM: 'Bermuda',
  IsoCode.BN: 'Brunei',
  IsoCode.BO: 'Bolivia',
  IsoCode.BQ: 'Caribbean Netherlands',
  IsoCode.BR: 'Brazil',
  IsoCode.BS: 'Bahamas',
  IsoCode.BT: 'Bhutan',
  IsoCode.BW: 'Botswana',
  IsoCode.BY: 'Belarus',
  IsoCode.BZ: 'Belize',
  IsoCode.CA: 'Canada',
  IsoCode.CC: 'Cocos (Keeling) Islands',
  IsoCode.CD: 'Congo (DRC)',
  IsoCode.CF: 'Central African Republic',
  IsoCode.CG: 'Congo (Republic)',
  IsoCode.CH: 'Switzerland',
  IsoCode.CI: "Côte d'Ivoire",
  IsoCode.CK: 'Cook Islands',
  IsoCode.CL: 'Chile',
  IsoCode.CM: 'Cameroon',
  IsoCode.CN: 'China',
  IsoCode.CO: 'Colombia',
  IsoCode.CR: 'Costa Rica',
  IsoCode.CU: 'Cuba',
  IsoCode.CV: 'Cape Verde',
  IsoCode.CW: 'Curaçao',
  IsoCode.CX: 'Christmas Island',
  IsoCode.CY: 'Cyprus',
  IsoCode.CZ: 'Czechia',
  IsoCode.DE: 'Germany',
  IsoCode.DJ: 'Djibouti',
  IsoCode.DK: 'Denmark',
  IsoCode.DM: 'Dominica',
  IsoCode.DO: 'Dominican Republic',
  IsoCode.DZ: 'Algeria',
  IsoCode.EC: 'Ecuador',
  IsoCode.EE: 'Estonia',
  IsoCode.EG: 'Egypt',
  IsoCode.EH: 'Western Sahara',
  IsoCode.ER: 'Eritrea',
  IsoCode.ES: 'Spain',
  IsoCode.ET: 'Ethiopia',
  IsoCode.FI: 'Finland',
  IsoCode.FJ: 'Fiji',
  IsoCode.FK: 'Falkland Islands',
  IsoCode.FM: 'Micronesia',
  IsoCode.FO: 'Faroe Islands',
  IsoCode.FR: 'France',
  IsoCode.GA: 'Gabon',
  IsoCode.GB: 'United Kingdom',
  IsoCode.GD: 'Grenada',
  IsoCode.GE: 'Georgia',
  IsoCode.GF: 'French Guiana',
  IsoCode.GG: 'Guernsey',
  IsoCode.GH: 'Ghana',
  IsoCode.GI: 'Gibraltar',
  IsoCode.GL: 'Greenland',
  IsoCode.GM: 'Gambia',
  IsoCode.GN: 'Guinea',
  IsoCode.GP: 'Guadeloupe',
  IsoCode.GQ: 'Equatorial Guinea',
  IsoCode.GR: 'Greece',
  IsoCode.GT: 'Guatemala',
  IsoCode.GU: 'Guam',
  IsoCode.GW: 'Guinea-Bissau',
  IsoCode.GY: 'Guyana',
  IsoCode.HK: 'Hong Kong',
  IsoCode.HN: 'Honduras',
  IsoCode.HR: 'Croatia',
  IsoCode.HT: 'Haiti',
  IsoCode.HU: 'Hungary',
  IsoCode.ID: 'Indonesia',
  IsoCode.IE: 'Ireland',
  IsoCode.IL: 'Israel',
  IsoCode.IM: 'Isle of Man',
  IsoCode.IN: 'India',
  IsoCode.IO: 'British Indian Ocean Territory',
  IsoCode.IQ: 'Iraq',
  IsoCode.IR: 'Iran',
  IsoCode.IS: 'Iceland',
  IsoCode.IT: 'Italy',
  IsoCode.JE: 'Jersey',
  IsoCode.JM: 'Jamaica',
  IsoCode.JO: 'Jordan',
  IsoCode.JP: 'Japan',
  IsoCode.KE: 'Kenya',
  IsoCode.KG: 'Kyrgyzstan',
  IsoCode.KH: 'Cambodia',
  IsoCode.KI: 'Kiribati',
  IsoCode.KM: 'Comoros',
  IsoCode.KN: 'Saint Kitts and Nevis',
  IsoCode.KP: 'North Korea',
  IsoCode.KR: 'South Korea',
  IsoCode.KW: 'Kuwait',
  IsoCode.KY: 'Cayman Islands',
  IsoCode.KZ: 'Kazakhstan',
  IsoCode.LA: 'Laos',
  IsoCode.LB: 'Lebanon',
  IsoCode.LC: 'Saint Lucia',
  IsoCode.LI: 'Liechtenstein',
  IsoCode.LK: 'Sri Lanka',
  IsoCode.LR: 'Liberia',
  IsoCode.LS: 'Lesotho',
  IsoCode.LT: 'Lithuania',
  IsoCode.LU: 'Luxembourg',
  IsoCode.LV: 'Latvia',
  IsoCode.LY: 'Libya',
  IsoCode.MA: 'Morocco',
  IsoCode.MC: 'Monaco',
  IsoCode.MD: 'Moldova',
  IsoCode.ME: 'Montenegro',
  IsoCode.MF: 'Saint Martin',
  IsoCode.MG: 'Madagascar',
  IsoCode.MH: 'Marshall Islands',
  IsoCode.MK: 'North Macedonia',
  IsoCode.ML: 'Mali',
  IsoCode.MM: 'Myanmar',
  IsoCode.MN: 'Mongolia',
  IsoCode.MO: 'Macao',
  IsoCode.MP: 'Northern Mariana Islands',
  IsoCode.MQ: 'Martinique',
  IsoCode.MR: 'Mauritania',
  IsoCode.MS: 'Montserrat',
  IsoCode.MT: 'Malta',
  IsoCode.MU: 'Mauritius',
  IsoCode.MV: 'Maldives',
  IsoCode.MW: 'Malawi',
  IsoCode.MX: 'Mexico',
  IsoCode.MY: 'Malaysia',
  IsoCode.MZ: 'Mozambique',
  IsoCode.NA: 'Namibia',
  IsoCode.NC: 'New Caledonia',
  IsoCode.NE: 'Niger',
  IsoCode.NF: 'Norfolk Island',
  IsoCode.NG: 'Nigeria',
  IsoCode.NI: 'Nicaragua',
  IsoCode.NL: 'Netherlands',
  IsoCode.NO: 'Norway',
  IsoCode.NP: 'Nepal',
  IsoCode.NR: 'Nauru',
  IsoCode.NU: 'Niue',
  IsoCode.NZ: 'New Zealand',
  IsoCode.OM: 'Oman',
  IsoCode.PA: 'Panama',
  IsoCode.PE: 'Peru',
  IsoCode.PF: 'French Polynesia',
  IsoCode.PG: 'Papua New Guinea',
  IsoCode.PH: 'Philippines',
  IsoCode.PK: 'Pakistan',
  IsoCode.PL: 'Poland',
  IsoCode.PM: 'Saint Pierre and Miquelon',
  IsoCode.PR: 'Puerto Rico',
  IsoCode.PS: 'Palestine',
  IsoCode.PT: 'Portugal',
  IsoCode.PW: 'Palau',
  IsoCode.PY: 'Paraguay',
  IsoCode.QA: 'Qatar',
  IsoCode.RE: 'Réunion',
  IsoCode.RO: 'Romania',
  IsoCode.RS: 'Serbia',
  IsoCode.RU: 'Russia',
  IsoCode.RW: 'Rwanda',
  IsoCode.SA: 'Saudi Arabia',
  IsoCode.SB: 'Solomon Islands',
  IsoCode.SC: 'Seychelles',
  IsoCode.SD: 'Sudan',
  IsoCode.SE: 'Sweden',
  IsoCode.SG: 'Singapore',
  IsoCode.SH: 'Saint Helena',
  IsoCode.SI: 'Slovenia',
  IsoCode.SJ: 'Svalbard and Jan Mayen',
  IsoCode.SK: 'Slovakia',
  IsoCode.SL: 'Sierra Leone',
  IsoCode.SM: 'San Marino',
  IsoCode.SN: 'Senegal',
  IsoCode.SO: 'Somalia',
  IsoCode.SR: 'Suriname',
  IsoCode.SS: 'South Sudan',
  IsoCode.ST: 'São Tomé and Príncipe',
  IsoCode.SV: 'El Salvador',
  IsoCode.SX: 'Sint Maarten',
  IsoCode.SY: 'Syria',
  IsoCode.SZ: 'Eswatini',
  IsoCode.TA: 'Tristan da Cunha',
  IsoCode.TC: 'Turks and Caicos Islands',
  IsoCode.TD: 'Chad',
  IsoCode.TG: 'Togo',
  IsoCode.TH: 'Thailand',
  IsoCode.TJ: 'Tajikistan',
  IsoCode.TK: 'Tokelau',
  IsoCode.TL: 'Timor-Leste',
  IsoCode.TM: 'Turkmenistan',
  IsoCode.TN: 'Tunisia',
  IsoCode.TO: 'Tonga',
  IsoCode.TR: 'Türkiye',
  IsoCode.TT: 'Trinidad and Tobago',
  IsoCode.TV: 'Tuvalu',
  IsoCode.TW: 'Taiwan',
  IsoCode.TZ: 'Tanzania',
  IsoCode.UA: 'Ukraine',
  IsoCode.UG: 'Uganda',
  IsoCode.US: 'United States',
  IsoCode.UY: 'Uruguay',
  IsoCode.UZ: 'Uzbekistan',
  IsoCode.VA: 'Vatican City',
  IsoCode.VC: 'Saint Vincent and the Grenadines',
  IsoCode.VE: 'Venezuela',
  IsoCode.VG: 'British Virgin Islands',
  IsoCode.VI: 'U.S. Virgin Islands',
  IsoCode.VN: 'Vietnam',
  IsoCode.VU: 'Vanuatu',
  IsoCode.WF: 'Wallis and Futuna',
  IsoCode.WS: 'Samoa',
  IsoCode.XK: 'Kosovo',
  IsoCode.YE: 'Yemen',
  IsoCode.YT: 'Mayotte',
  IsoCode.ZA: 'South Africa',
  IsoCode.ZM: 'Zambia',
  IsoCode.ZW: 'Zimbabwe',
};
