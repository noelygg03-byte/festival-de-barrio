import 'package:flutter/widgets.dart';

/// Imagen de portada de una edición.
///
/// La Feria del Caballo, el Gran Premio de MotoGP, las Zambombas y el
/// Mercadillo tienen su imagen a sangre; el resto usa la ilustración del
/// mercado vecinal (con fondo transparente, se pinta sobre un cielo).
const _horseFairPhoto = 'assets/images/feria_caballo_2027.jpg';
const _motoGpPhoto = 'assets/images/motogp_jerez_2027.jpg';
const _zambombaPhoto = 'assets/images/zambombas_navidad_2026.jpg';
const _christmasMarketPhoto = 'assets/images/mercadillo_navidad_2026.jpg';
const _marketIllustration =
    'assets/images/Mercado vecinal con música y color.png';

String _title(Map<String, dynamic> edition) =>
    (edition['title'] as String? ?? '').toLowerCase();

String editionCoverAsset(Map<String, dynamic> edition) {
  if (edition['title'] == 'Feria del Caballo 2027') return _horseFairPhoto;
  final title = _title(edition);
  if (title.contains('motogp')) return _motoGpPhoto;
  if (title.contains('zambomba')) return _zambombaPhoto;
  if (title.contains('mercadillo')) return _christmasMarketPhoto;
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
/// Zambombas: los que cantan alrededor de la candela.
Alignment editionCoverAlignment(Map<String, dynamic> edition) =>
    switch (editionCoverAsset(edition)) {
      _motoGpPhoto => const Alignment(0.6, -0.6),
      _zambombaPhoto => const Alignment(-0.1, -0.3),
      // Mercadillo: los puestos de madera y la gente paseando por el Arenal.
      _christmasMarketPhoto => const Alignment(0, 0.42),
      _ => const Alignment(0, -0.6),
    };

/// True si la cabecera debe usar [editionCoverAlignment] y no centrar la
/// foto (la Feria se ve centrada en el banner de Archivos).
bool editionCoverHasCustomFraming(Map<String, dynamic> edition) {
  final asset = editionCoverAsset(edition);
  return asset == _motoGpPhoto ||
      asset == _zambombaPhoto ||
      asset == _christmasMarketPhoto;
}

/// Etiqueta de la transición Hero de la portada (tarjeta → cabecera).
String editionHeroTag(Map<String, dynamic> edition) =>
    'edition-cover-${edition['id']}';
