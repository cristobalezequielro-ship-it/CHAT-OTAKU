/// Países para mostrar una banderita discreta en el perfil
const paises = {
  'MX': 'México',
  'AR': 'Argentina',
  'BO': 'Bolivia',
  'BR': 'Brasil',
  'CL': 'Chile',
  'CO': 'Colombia',
  'CR': 'Costa Rica',
  'CU': 'Cuba',
  'DO': 'República Dominicana',
  'EC': 'Ecuador',
  'SV': 'El Salvador',
  'ES': 'España',
  'US': 'Estados Unidos',
  'GT': 'Guatemala',
  'HN': 'Honduras',
  'NI': 'Nicaragua',
  'PA': 'Panamá',
  'PY': 'Paraguay',
  'PE': 'Perú',
  'PR': 'Puerto Rico',
  'UY': 'Uruguay',
  'VE': 'Venezuela',
  'CA': 'Canadá',
  'FR': 'Francia',
  'DE': 'Alemania',
  'IT': 'Italia',
  'PT': 'Portugal',
  'GB': 'Reino Unido',
  'JP': 'Japón',
  'KR': 'Corea del Sur',
  'CN': 'China',
  'PH': 'Filipinas',
  'ID': 'Indonesia',
  'IN': 'India',
  'RU': 'Rusia',
  'AU': 'Australia',
};

/// Código de 2 letras -> emoji de bandera
String bandera(String codigo) {
  if (codigo.length != 2) return '';
  final a = codigo.toUpperCase().codeUnits;
  return String.fromCharCodes(a.map((c) => 0x1F1E6 + c - 65));
}
