import 'package:flutter/widgets.dart';

/// Imagen de portada de una edición.
///
/// La Feria del Caballo y el Gran Premio de MotoGP tienen su foto; el resto
/// usa la ilustración del mercado vecinal (con fondo transparente, se pinta
/// sobre un cielo).
const _horseFairPhoto = 'assets/images/feria_caballo_2027.jpg';
const _motoGpPhoto = 'assets/images/motogp_jerez_2027.jpg';
const _marketIllustration =
    'assets/images/Mercado vecinal con música y color.png';

bool _isMotoGp(Map<String, dynamic> edition) =>
    (edition['title'] as String? ?? '').toLowerCase().contains('motogp');

String editionCoverAsset(Map<String, dynamic> edition) {
  if (edition['title'] == 'Feria del Caballo 2027') return _horseFairPhoto;
  if (_isMotoGp(edition)) return _motoGpPhoto;
  return _marketIllustration;
}

/// True si la portada es una foto a sangre; false si es una ilustración
/// recortada que necesita un fondo detrás.
bool editionCoverIsPhoto(Map<String, dynamic> edition) =>
    editionCoverAsset(edition) != _marketIllustration;

/// Encuadre de la foto de portada cuando la cabecera la recorta.
///
/// Feria: algo por encima del centro (cocheros y caballos bajo los arcos).
/// MotoGP: el piloto en primer plano, a la derecha.
Alignment editionCoverAlignment(Map<String, dynamic> edition) =>
    editionCoverAsset(edition) == _motoGpPhoto
    ? const Alignment(0.6, -0.6)
    : const Alignment(0, -0.6);

/// Etiqueta de la transición Hero de la portada (tarjeta → cabecera).
String editionHeroTag(Map<String, dynamic> edition) =>
    'edition-cover-${edition['id']}';
