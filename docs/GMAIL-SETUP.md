# Conectar Gmail (Nequi)

Pulso puede leer los correos que te envía Nequi y registrar tus movimientos (ADR-0010). Para eso necesitas un
**ID de cliente de Google** propio. Es gratis y se configura una sola vez. Sin él la app funciona igual y en
Ajustes → Conexiones → Gmail (Nequi) aparece **No configurado**.

Los nombres de los menús son los de la consola de Google al escribir esta guía; pueden cambiar un poco.

## 1. Crear el proyecto

1. Entra a <https://console.cloud.google.com/> con tu cuenta de Google.
2. Selector de proyectos (arriba) → **Proyecto nuevo** → nombre `Pulso` → **Crear**. Déjalo seleccionado.

## 2. Activar la API de Gmail

1. **APIs y servicios → Biblioteca**, busca **Gmail API**.
2. **Habilitar**.

## 3. Pantalla de consentimiento

1. **APIs y servicios → Pantalla de consentimiento de OAuth** (o **Google Auth Platform**) → **Comenzar**.
2. Nombre de la app: `Pulso`. Correo de asistencia y de contacto: el tuyo.
3. Público: **Externo**. Estado de publicación: déjalo en **Prueba** (Testing). **No** pulses "Publicar".
4. **Público → Usuarios de prueba → Agregar usuarios**: agrega la cuenta de Gmail donde recibes los correos de Nequi.
5. **Acceso a los datos → Agregar o quitar permisos**: marca solo
   `https://www.googleapis.com/auth/gmail.readonly` → **Actualizar** → **Guardar**.

## 4. Crear el cliente de iOS

1. **APIs y servicios → Credenciales → Crear credenciales → ID de cliente de OAuth**.
2. Tipo de aplicación: **iOS**.
3. ID del paquete (Bundle ID): `XTL-<TU-ID>.com.mauromm.pulso` (cópialo de Pulso → Ajustes → Diagnóstico → **Bundle ID**)
4. Deja vacíos App Store ID y Team ID, y **Crear**.
5. Copia el **ID de cliente**: termina en `.apps.googleusercontent.com`.

¿Por qué ese Bundle ID? El proyecto usa `com.mauromm.pulso`, pero xtool lo cambia a `XTL-<TU-ID>.com.mauromm.pulso`
al firmar con tu cuenta gratuita de Apple, y ese es el que queda instalado. Usa siempre el que muestra la app.

Los clientes de iOS no tienen secreto: no hay nada más que copiar.

## 5. Dárselo a la app

```bash
cd ~/projects/Pulso
gh variable set GOOGLE_IOS_CLIENT_ID --body "TU-ID.apps.googleusercontent.com"
gh workflow run ios.yml --ref main      # o la rama que quieras instalar
```

Instala el nuevo IPA con [INSTALL-IOS.md](INSTALL-IOS.md). La CI escribe `ios/Config/Google.xcconfig` a partir de
la variable; ese archivo no se sube al repositorio. El ID de cliente no es un secreto (va dentro de la app).

Para compilar en un Mac, crea `ios/Config/Google.xcconfig`:

```
GOOGLE_IOS_CLIENT_ID = 123-abc.apps.googleusercontent.com
GOOGLE_REVERSED_CLIENT_ID = com.googleusercontent.apps.123-abc
```

## 6. Conectar

1. Pulso → **Ajustes → Conexiones → Gmail (Nequi) → Conectar con Google**.
2. Elige tu cuenta. Google avisa que **no verificó la app**: es tu propio proyecto en modo de prueba; **Continuar**.
3. Marca la casilla para **ver tus mensajes de correo** y continúa.
4. La primera vez se leen los correos de Nequi de los últimos 60 días.

## Bueno saber

- **Cada 7 días hay que conectar de nuevo.** Google vence los permisos de los proyectos en Prueba a los 7 días.
  Pulso avisa, y basta con tocar **Conectar**. No se pierden ni se duplican movimientos.
- **No es en tiempo real.** Sincroniza al abrir la app (máximo cada 10 minutos), al deslizar hacia abajo en
  Movimientos, con **Sincronizar ahora** y, cuando iOS lo decide, en segundo plano.
- **Qué puede ver y qué lee.** El permiso de Google (`gmail.readonly`) cubre técnicamente **todo** tu buzón, sin poder
  cambiar nada. Pulso solo busca correos de Nequi, revisa los encabezados de los que encuentra (remitente,
  destinatario, asunto y verificación) y lee completos únicamente los de movimientos verificados de Nequi.
- **Qué guarda:** monto, fecha, comercio o persona, tu dirección de Gmail y el identificador de cada correo (para no
  importarlo dos veces). Nunca el texto del correo. Los permisos quedan en el llavero del iPhone.
- **Por revisar.** Los movimientos dudosos (por ejemplo, un correo que no iba dirigido a tu cuenta) quedan en
  **Inicio → Por revisar** para que los confirmes, edites o descartes.
- **Correos que no se pudieron leer.** Si Nequi cambia un formato, la app te dice cuántos correos no entendió.
- **Desconectar** (o **Borrar todos los datos**) borra el permiso del iPhone y le pide a Google que lo quite. Si
  estabas sin internet, quítalo también en <https://myaccount.google.com/permissions>.

## Problemas

| Qué ves | Qué hacer |
|---|---|
| **No configurado** | Falta la variable `GOOGLE_IOS_CLIENT_ID` al compilar. Repite el paso 5. |
| *Error 403: access_denied* en Google | Tu cuenta no está en **Usuarios de prueba** (paso 3). |
| *Error 400: redirect_uri_mismatch* o *invalid_client* | El ID no es de un cliente **iOS**, o está mal copiado. |
| "La API de Gmail no está activada…" | Paso 2; espera unos minutos y reintenta. |
| "Falta el permiso para leer correos…" | Conecta de nuevo y marca la casilla de Gmail. |
| "…Google no confirmó…" al desconectar | Quita el acceso en <https://myaccount.google.com/permissions>. |
| "No pudimos usar el llavero del iPhone." | Desbloquea el iPhone, reinstala con `xtool` y reintenta. |
