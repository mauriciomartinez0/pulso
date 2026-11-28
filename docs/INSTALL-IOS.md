# Instalar Pulso en el iPhone (desde Linux)

La app se compila en GitHub Actions (macOS + Xcode) y se instala desde Linux con
[xtool](https://github.com/xtool-org/xtool), que la firma con tu cuenta gratuita de Apple (ver ADR-0002).

## Requisitos

- `gh` autenticado y `xtool` con sesión iniciada (`xtool auth`).
- **xtool 2.0.0-beta.2 o superior.** La 1.24.0 quita el App Group en cuentas gratuitas
  (lo marca como capacidad de pago) y el widget no ve los datos. La beta está en
  `~/.local/share/xtool-beta/xtool`.
- iPhone conectado por USB, desbloqueado y con "Confiar en este computador" aceptado.
- Modo de desarrollador activado en el iPhone (Ajustes → Privacidad y seguridad → Modo de desarrollador).

## 1. Descargar el IPA del último build verde

```bash
cd ~/projects/Pulso
gh run list --workflow ios.yml --branch main --status success -L 1   # anota el ID
rm -f Pulso.ipa
gh run download <ID> -n Pulso-ipa      # deja Pulso.ipa en la carpeta actual
```

Sin `<ID>`, `gh run download -n Pulso-ipa` te deja elegir el run de forma interactiva.

## 2. Instalar

```bash
~/.local/share/xtool-beta/xtool install --usb Pulso.ipa
```

xtool cambia los identificadores a `XTL-<id>.com.mauromm.pulso` (y el App Group a
`group.XTL-<id>.com.mauromm.pulso`); la app lo deriva sola en tiempo de ejecución (ADR-0005).
Con la cuenta gratuita la instalación vence a los **7 días**: repite el `xtool install` para renovarla.

Si la primera instalación falla con *"An Application Group with Identifier ... is not available"*,
vuelve a ejecutarla: la app y el widget crean el grupo a la vez y la segunda petición choca.

## 3. Confiar en el perfil de desarrollador

La primera vez iOS no deja abrir la app:
Ajustes → General → VPN y gestión de dispositivos → (tu Apple ID) → **Confiar**.

## 4. Comprobar el App Group

Abre Pulso → pestaña **Ajustes**. En la sección **Diagnóstico** debe aparecer:

- **App Group**: `group.XTL-<id>.com.mauromm.pulso`
- **Contenedor compartido**: **Disponible** (en verde). Si dice "No disponible", el App Group no quedó
  en la firma; avísame con una captura.

Registra un gasto con el botón **+** y luego añade el widget **Pulso → Gastado este mes** a la pantalla
de inicio: debe mostrar el mismo total que **Inicio** en la app.

## 5. Probar la automatización de Mensajes

1. Abre **Atajos** → pestaña **Automatización** → **+** (Nueva automatización).
2. Elige **Mensaje**.
3. En **El mensaje contiene**, escribe `compra`. (Opcional: en **Remitente**, el número del banco.)
4. Marca **Ejecutar inmediatamente** (y desactiva "Notificar al ejecutar" si quieres) → **Siguiente**.
5. **Nueva automatización en blanco** → **Agregar acción** → busca **Pulso** →
   **Registrar movimiento de Pulso**.
6. Toca el campo **Texto del mensaje** y elige la variable **Entrada del atajo**
   (Shortcut Input; si aparece "Mensaje", usa su propiedad **Contenido**).
7. Guarda.

Prueba: pide a alguien (o envíate desde otro dispositivo) un SMS/iMessage que contenga la palabra
`compra`, por ejemplo `Bancolombia: compra por $45.900 en EXITO`. Sin abrir la app:

- Debe aparecer el aviso de Atajos con **"Mensaje guardado en Pulso para revisar"**.
- Al abrir Pulso, **Inicio** muestra el indicador **Por revisar** (signo de pregunta) con el número de
  mensajes recibidos. Pulso todavía no guarda el texto del mensaje ni lo convierte en movimiento: eso llega
  en la fase 2 (lector de mensajes).

También puedes probar la acción a mano: Atajos → nuevo atajo → acción **Registrar movimiento de Pulso**
con un texto fijo → ▶︎.

## Problemas comunes

- **La acción no aparece en Atajos**: abre Pulso una vez y espera unos segundos; si sigue sin aparecer,
  reinicia el iPhone. El build de CI verifica que `Metadata.appintents` esté dentro de la app.
- **Límite de apps**: la cuenta gratuita permite 3 App IDs activos; Pulso usa 2 (app + widget).
