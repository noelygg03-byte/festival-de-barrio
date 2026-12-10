"""Genera las plantillas de correo de Festival de Barrio con el estilo de la app."""

BASE = "https://festivaldebarrio.es/email"

# Colores de la app (lib/app/festival_app.dart y auth_page.dart)
VERDE = "#087F4E"
VERDE_BOTON = "#078849"
TINTA = "#10251D"
GRIS = "#5F6B64"
CREMA = "#FFF8E3"
FONDO = "#FFFCF4"
BORDE = "#F0EDE4"
NARANJA = "#F28A1C"
AMARILLO = "#FFC233"
ROJO = "#E8553B"

FUENTE = "'Nunito', 'Trebuchet MS', 'Segoe UI', Arial, sans-serif"


def banderines():
    """Tira de colores que recuerda a los banderines de la pantalla de inicio."""
    colores = [VERDE, NARANJA, AMARILLO, ROJO] * 4
    celdas = "".join(
        f'<td height="6" style="height:6px;line-height:6px;font-size:0;background:{c};">&nbsp;</td>'
        for c in colores
    )
    return (
        '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">'
        f"<tr>{celdas}</tr></table>"
    )


def boton(url, texto):
    return f"""
<table role="presentation" cellpadding="0" cellspacing="0" border="0" align="center" style="margin:8px auto 4px;">
  <tr>
    <td align="center" bgcolor="{VERDE_BOTON}" style="border-radius:999px;background:{VERDE_BOTON};">
      <a href="{url}" target="_blank"
         style="display:inline-block;padding:15px 34px;font-family:{FUENTE};font-size:16px;font-weight:800;color:#ffffff;text-decoration:none;border-radius:999px;">
        {texto}
      </a>
    </td>
  </tr>
</table>"""


def enlace_alternativo(url):
    return f"""
<p style="margin:22px 0 0;font-family:{FUENTE};font-size:12px;line-height:1.5;color:{GRIS};text-align:center;">
  Si el botón no funciona, copia y pega este enlace en tu navegador:<br>
  <a href="{url}" style="color:{VERDE};word-break:break-all;">{url}</a>
</p>"""


def pagina(asunto, preheader, titulo, cuerpo, nota_pie):
    return f"""<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light">
<meta name="supported-color-schemes" content="light">
<title>{asunto}</title>
<link href="https://fonts.googleapis.com/css2?family=Nunito:wght@400;700;800;900&display=swap" rel="stylesheet">
<style>
  @media only screen and (max-width: 620px) {{
    .card {{ width: 100% !important; }}
    .full {{ width: 100% !important; height: auto !important; }}
  }}
</style>
</head>
<body style="margin:0;padding:0;background:{CREMA};">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;color:{CREMA};">{preheader}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="{CREMA}" style="background:{CREMA};">
  <tr>
    <td align="center" style="padding:28px 12px;">
      <table role="presentation" class="card" width="600" cellpadding="0" cellspacing="0" border="0"
             style="width:600px;max-width:100%;background:#ffffff;border:1px solid {BORDE};border-radius:22px;overflow:hidden;">
        <tr>
          <td style="padding:0;line-height:0;">
            <a href="https://festivaldebarrio.es" target="_blank">
              <img class="full" src="{BASE}/cabecera.jpg" width="600" alt="Festival de Barrio"
                   style="display:block;width:100%;min-width:100%;height:auto;border:0;">
            </a>
          </td>
        </tr>
        <tr><td style="padding:0;">{banderines()}</td></tr>
        <tr>
          <td style="padding:34px 36px 30px;background:{FONDO};">
            <h1 style="margin:0 0 14px;font-family:{FUENTE};font-size:26px;line-height:1.25;font-weight:900;color:{VERDE};text-align:center;">
              {titulo}
            </h1>
            {cuerpo}
          </td>
        </tr>
        <tr>
          <td style="padding:0;line-height:0;">
            <img class="full" src="{BASE}/pie.jpg" width="600" alt=""
                 style="display:block;width:100%;min-width:100%;height:auto;border:0;">
          </td>
        </tr>
        <tr>
          <td style="padding:18px 30px 22px;background:#1C5B3F;">
            <p style="margin:0;font-family:{FUENTE};font-size:12px;line-height:1.6;color:#D8F6D8;text-align:center;">
              {nota_pie}<br>
              <a href="https://festivaldebarrio.es" style="color:#FFD166;font-weight:700;text-decoration:none;">festivaldebarrio.es</a>
              &nbsp;·&nbsp; Organiza el festival junto a tu equipo
            </p>
          </td>
        </tr>
      </table>
    </td>
  </tr>
</table>
</body>
</html>
"""


def parrafo(texto):
    return (
        f'<p style="margin:0 0 16px;font-family:{FUENTE};font-size:16px;line-height:1.6;'
        f'color:{TINTA};text-align:center;">{texto}</p>'
    )


# ---------- Supabase Auth: confirmar registro ----------
CONF_URL = "{{ .ConfirmationURL }}"
confirmacion = pagina(
    "Confirma tu correo · Festival de Barrio",
    "Un clic y ya formas parte del equipo del festival.",
    "¡Bienvenido al festival! 🎪",
    parrafo("Gracias por registrarte en <strong>Festival de Barrio</strong>.")
    + parrafo("Solo falta un paso: confirma tu dirección de correo para activar tu cuenta y empezar a organizar con tu equipo.")
    + boton(CONF_URL, "Confirmar mi correo")
    + enlace_alternativo(CONF_URL),
    "Si no has creado esta cuenta, puedes ignorar este correo.",
)

# ---------- Supabase Auth: restablecer contraseña ----------
reset = pagina(
    "Restablece tu contraseña · Festival de Barrio",
    "Elige una contraseña nueva para tu cuenta.",
    "¿Has olvidado tu contraseña?",
    parrafo("No pasa nada, nos ocurre a todos. Hemos recibido una solicitud para restablecer la contraseña de tu cuenta.")
    + parrafo("Pulsa el botón para elegir una nueva:")
    + boton(CONF_URL, "Elegir nueva contraseña")
    + enlace_alternativo(CONF_URL)
    + f'<p style="margin:22px 0 0;font-family:{FUENTE};font-size:13px;line-height:1.5;color:{GRIS};text-align:center;">'
    "Por seguridad, el enlace caduca en poco tiempo y solo se puede usar una vez.</p>",
    "Si no has pedido cambiar la contraseña, ignora este correo: tu cuenta sigue segura.",
)

# ---------- Supabase Auth: invitación desde el panel de administración ----------
invitacion_cuenta = pagina(
    "Te han invitado a Festival de Barrio",
    "Activa tu cuenta y elige tu contraseña.",
    "¡Te damos la bienvenida! 🎪",
    parrafo("La administración de <strong>Festival de Barrio</strong> te ha creado una cuenta para que organices el festival con tu equipo.")
    + parrafo("Pulsa el botón, elige tu contraseña y ya podrás entrar:")
    + boton(CONF_URL, "Activar mi cuenta")
    + enlace_alternativo(CONF_URL),
    "Si no esperabas esta invitación, puedes ignorar este correo.",
)
open("invitacion_cuenta.html", "w", encoding="utf-8").write(invitacion_cuenta)

open("confirmacion.html", "w", encoding="utf-8").write(confirmacion)
open("reset.html", "w", encoding="utf-8").write(reset)

# ---------- Invitación (función send-invitation-email) ----------
# Se exportan las piezas para insertarlas en la función de Deno.
partes = {
    "FUENTE": FUENTE,
    "pagina": pagina,
    "parrafo": parrafo,
    "boton": boton,
}

ACCION_URL = "https://festivaldebarrio.es"
invitacion_cuerpo = (
    parrafo("¡Te han invitado a organizar un festival!")
    + f"""
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:6px 0 22px;">
  <tr>
    <td align="center" style="padding:20px 18px;background:#ffffff;border:1px solid {BORDE};border-radius:18px;">
      <p style="margin:0 0 6px;font-family:{FUENTE};font-size:12px;font-weight:800;letter-spacing:1.5px;text-transform:uppercase;color:{NARANJA};">Festival</p>
      <p style="margin:0 0 14px;font-family:{FUENTE};font-size:22px;line-height:1.3;font-weight:900;color:{TINTA};">__TITULO__</p>
      <span style="display:inline-block;padding:6px 14px;border-radius:999px;background:#D8F6D8;font-family:{FUENTE};font-size:13px;font-weight:800;color:{VERDE};">Rol: __ROL__</span>
    </td>
  </tr>
</table>
<p style="margin:0 0 10px;font-family:{FUENTE};font-size:15px;line-height:1.5;color:{TINTA};text-align:center;">Tu código de invitación:</p>
<table role="presentation" cellpadding="0" cellspacing="0" border="0" align="center" style="margin:0 auto 22px;">
  <tr>
    <td align="center" style="padding:14px 26px;background:{CREMA};border:2px dashed {AMARILLO};border-radius:14px;">
      <span style="font-family:'Courier New',Courier,monospace;font-size:26px;font-weight:700;letter-spacing:4px;color:{TINTA};">__CODIGO__</span>
    </td>
  </tr>
</table>
"""
    + parrafo('Entra en Festival de Barrio, pulsa <strong>«Aceptar invitación»</strong> y escribe este código.')
    + "__BOTON__"
)
invitacion = pagina(
    "Invitación a __TITULO_ASUNTO__ · Festival de Barrio",
    "Tienes una invitación para unirte a un festival.",
    "¡Tienes una invitación! 🎉",
    invitacion_cuerpo,
    "Si no esperabas esta invitación, puedes ignorar este correo.",
)
open("invitacion_plantilla.html", "w", encoding="utf-8").write(invitacion)
open("invitacion_boton.html", "w", encoding="utf-8").write(boton("__URL__", "Ir a Festival de Barrio"))
# Vista previa con datos de ejemplo
prev = (invitacion.replace("__TITULO_ASUNTO__", "Feria del Caballo 2027").replace("__TITULO__", "Feria del Caballo 2027")
        .replace("__ROL__", "Editora o editor").replace("__CODIGO__", "PRUEBA-123")
        .replace("__BOTON__", boton(ACCION_URL, "Ir a Festival de Barrio")))
open("invitacion_preview.html", "w", encoding="utf-8").write(prev)
