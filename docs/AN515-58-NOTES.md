# Notas técnicas — Acer Nitro AN515-58

Documento de trabajo del fork. Recoge lo que se sabe del modelo, las decisiones tomadas y las limitaciones conocidas.

## 1. Hardware y sistema

| Dato | Valor |
|---|---|
| Modelo | Acer Nitro AN515-58 |
| BIOS | V2.21 (2026-06-09) |
| Placa | `Jimny_ADH` |
| CPU | Intel 12.ª generación (Alder Lake) |
| GPU | Intel UHD + NVIDIA RTX 2050 |
| Distro | Debian 13 (trixie) |
| Kernel | `6.12.121` / `6.12.122` (DKMS) |
| Secure Boot | Activado (shim de Debian) |

## 2. Cadena de control

```
DAMX GUI (Avalonia/.NET 9)
        │  socket /var/run/DAMX.sock
        ▼
DAMX-Daemon (Python, root)
        │  escritura/lectura sysfs
        ▼
linuwu_sense.ko
        │  WMI / EC Acer
        ▼
Hardware (fans, perfiles, RGB)
```

Rutas principales:

```text
/sys/module/linuwu_sense/drivers/platform:acer-wmi/acer-wmi/
├── nitro_sense/
│   ├── fan_speed
│   ├── battery_limiter
│   ├── battery_calibration
│   ├── backlight_timeout
│   └── usb_charging
└── four_zoned_kb/
    ├── per_zone_mode
    └── four_zone_mode
```

El daemon espera exactamente el módulo `linuwu_sense`; por eso el fork conserva ese nombre y esas rutas.

## 3. Estado del soporte

- El AN515-58 está en la lista de compatibilidad de DAMX con el perfil `nitro_sense`.
- `acer_wmi` (driver de serie) expone perfiles térmicos, pero **no** fans ni RGB.
- Para fans y RGB hace falta `linuwu_sense`.
- No existe el perfil `turbo` en este equipo; las opciones reales son:
  `low-power quiet balanced balanced-performance performance`.

## 4. El problema del RGB (crítico)

En el AN515-58, el driver estándar de `Div-Linuwu-Sense` detecta el teclado de 4 zonas (`four_zone_kb = 1`), pero las escrituras RGB **no encienden el teclado**. En modo estático incluso puede apagarlo.

Referencias:

- DAMX #241: <https://github.com/PXDiv/Div-Acer-Manager-Max/issues/241>
- Linuwu-Sense #99: <https://github.com/0x7375646F/Linuwu-Sense/issues/99>
- Fix de `fabiannabil1`: <https://github.com/fabiannabil1/Linuwu-AN515-58-Linuwu-Sense-Fix>
- Reescritura en `acer-wmi-linuwu`: commit `bb49054` de <https://github.com/adityaruplaha/acer-wmi-linuwu>

El protocolo alternativo hace lo siguiente:

1. Consulta `GET_GAMING_SYS_INFO`.
2. Enciende las zonas con `SET_GAMING_LED`.
3. Escribe cada zona con el método 6, en 4 bytes y con el brillo aplicado.
4. Activa el modo estático con el payload de 16 bytes del método 20.

Este fork porta ese protocolo a `driver/src/linuwu_sense.c` manteniendo el nombre del módulo (`linuwu_sense`).

**Estado de la implementación (probado en hardware, 2026-12-11):**

- Nuevo campo de quirk `an515_58_rgb_fix`, activado solo en `quirk_acer_nitro_an515_58`.
- El AN515-46 conserva el protocolo estándar (`quirk_acer_nitro_an515_46`), porque el alternativo no está probado en ese modelo.
- `set_kb_status()` usa los bytes `{0, 1}` (índice 8 en cero, bandera de onda en el índice 3) cuando el quirk está activo.
- `set_per_zone_color()` delega en `an515_58_write_zones()`, que hace `GET_GAMING_SYS_INFO` → `SET_GAMING_LED` → 4× método 6 con brillo aplicado → modo estático (método 20).
- `four_zone_mode` con `mode=0` también usa `an515_58_write_zones()` replicando el color en las cuatro zonas. Sin esto, la ruta estándar apagaba el teclado.
- La restauración desde `/etc/four_zone_kb_state` reescribe los colores ya atenuados sin volver a aplicar el brillo, para no oscurecer el teclado en cada arranque.
- El modo 7 (twinkling) **no está implementado por el firmware** del AN515-58: escribir `7,...` apagaba el teclado. Ahora se rechaza con `-EOPNOTSUPP` y la iluminación actual se mantiene.
- Parche reproducible: `driver/patches/0002-an515-58-rgb-protocol.patch` (verificado: aplica sobre la base y reproduce el árbol exacto).
- Evidencias: `docs/evidence/2026-12-11/06-rgb-static.txt`, `07-rgb-dynamic.txt` (+ `07-rgb-dynamic.mp4`), `08-rgb-static-fix.txt`, `09-rgb-mode7-guard.txt`.

**Modos dinámicos verificados:**

| Modo | Efecto | Estado |
|---|---|---|
| 0 | Static | ✅ (color uniforme por el protocolo alternativo) |
| 1 | Breathing | ✅ |
| 2 | Neon | ✅ |
| 3 | Wave | ✅ |
| 4 | Shifting | ✅ |
| 5 | Zoom | ✅ |
| 6 | Meteor | ✅ |
| 7 | Twinkling | ❌ no implementado por el firmware; se rechaza |

La referencia de Jafar para este modelo solo documenta los modos 0–5; el 6 funcionó igualmente en las pruebas. El brillo se aplica por zona (20 % → `0x33`, 100 % → `0xff`) y la diferencia es visible en hardware.

**Riesgo residual:** el equipo de referencia usa BIOS V2.21. Una actualización de BIOS podría cambiar el comportamiento del EC; si eso pasa, repetir las pruebas de `docs/TEST-MATRIX.md` antes de dar el soporte por bueno.

## 5. Decisión sobre el kernel

- El código declara compatibilidad con 6.12 solo para `unaligned.h`, pero la API de `platform_profile` que usa (`platform_profile_ops`, `devm_platform_profile_register`, `platform_profile_notify(dev)`) llegó en **6.14**.
- Por eso el driver actual **no compilaba** en 6.12. Se añadió una capa de compatibilidad condicional (`#if LINUX_VERSION_CODE < KERNEL_VERSION(6,14,0)`) que usa la API antigua `platform_profile_handler`.
- Con ese cambio, `driver/src/linuwu_sense.ko` compila limpiamente en `6.12.121+deb13-amd64`.
- El parche está en `driver/patches/0001-platform-profile-kernel-6.12.patch`.
- **No se actualizará a backports 7.x** durante el desarrollo: el driver NVIDIA 550.163.01 es la dependencia más frágil y no queremos mezclar dos cambios de riesgo.

Si en el futuro se sube de kernel, la ruta nueva (≥ 6.14) sigue disponible sin cambios.

## 6. Secure Boot y MOK

Secure Boot está activado. El módulo se firma con una clave MOK propia:

```text
/var/lib/damx/secureboot/MOK.priv   (root, nunca al repositorio)
/var/lib/damx/secureboot/MOK.der
```

Pasos: generar clave → firmar `.ko` → `mokutil --import` → reiniciar → enrollar en la pantalla azul.

El flujo está automatizado en `scripts/mok-sign.sh`:

```zsh
./scripts/mok-sign.sh          # genera la clave si no existe
sudo ./scripts/mok-sign.sh     # firma driver/src/linuwu_sense.ko
```

Detalles importantes:

- `mokutil --test-key` **devuelve 0 aunque la clave no esté inscrita** en algunas versiones. El script compara la huella SHA-1 real contra `mokutil --list-enrolled` y `mokutil --list-new`.
- El script devuelve el `.ko` al usuario que invocó `sudo`, para no bloquear futuras compilaciones.
- **No recompilar entre la firma y la carga**: cualquier `make` vuelve a enlazar el `.ko` y le quita la firma. Orden correcto:
  `make -C driver` → `sudo ./scripts/mok-sign.sh` → `sudo insmod driver/src/linuwu_sense.ko`.
- La clave privada vive en `/var/lib/damx/secureboot/` (root, `0600`) y nunca se sube al repositorio.

Cada vez que se recompile el módulo hay que volver a firmarlo. Desde la Fase 3
esto lo automatiza `scripts/local-setup.sh` (firma tras compilar y antes de
`make install`, sin recompilar entre ambos pasos).

## 7. Limitaciones de firmware

- **Battery limiter:** en BIOS ≥ V2.19 la orden se acepta pero no tiene efecto (DAMX #184). Es comportamiento del firmware; no se promete como funcional.
- **LCD override:** requiere forzar `nitro_v4`; fuera del alcance inicial.
- **Turbo:** no existe en este modelo.
- **Teclado:** es de 4 zonas, no por tecla.

## 8. Recuperación

Si el módulo falla o el teclado queda apagado:

```zsh
sudo make -C driver uninstall
sudo rmmod linuwu_sense 2>/dev/null
sudo rm -f /etc/modprobe.d/blacklist-acer_wmi.conf
sudo modprobe acer_wmi
```

Antes de reiniciar tras un fallo, comprobar:

```zsh
lsmod | grep -E 'linuwu_sense|acer_wmi'
sudo dmesg | tail -100
```

## 9. Evidencias

Las pruebas reales se guardan en `docs/evidence/`. Ver `docs/EVIDENCE.md`.

## 10. Entorno de desarrollo (VSCode)

Si VSCode marca en rojo los `#include <linux/...>` con mensajes como
`cannot open source file "linux/init.h"`, **no es un error de sintaxis del C**.
El C/C++ IntelliSense no conoce las rutas de los headers del kernel, que en
Debian viven en `/usr/src/linux-headers-*` y no en `/usr/include`. El módulo
compila correctamente con `make`.

Para generar la configuración de IntelliSense con el kernel en ejecución:

```zsh
./scripts/gen-vscode-config.sh
```

Luego, en VSCode:

1. `Ctrl+Shift+P` → `C/C++: Reset IntelliSense Database`
2. `Ctrl+Shift+P` → `Developer: Reload Window`

El archivo generado es `.vscode/c_cpp_properties.json`. Hay que regenerarlo
después de cambiar de kernel. `.vscode/settings.json` oculta los artefactos
(`.o`, `.ko`, `.mod.c`, `.*.cmd`) para que no aparezcan en el explorador ni
IntelliSense intente analizarlos.

Diagnóstico rápido para confirmar que el problema es solo del editor:

```zsh
make -C driver clean
make -C driver
```

Si `make` termina con `linuwu_sense.ko` y sin errores, el código está bien.

## 11. Integración con DAMX (Fase 2)

Con el módulo cargado, `DAMX-Daemon` v0.5.2 detecta estas features:

```text
fan_speed, battery_limiter, thermal_profile, four_zone_mode,
usb_charging, battery_calibration, per_zone_mode, backlight_timeout
```

Comprobaciones hechas desde la GUI (2026-12-13):

- **Perfiles:** el botón "Performance" envía `balanced-performance`, el nombre que
  expone el firmware en `platform_profile`; "Balanced" vuelve a `balanced`.
- **RGB:** el RGB estático de 4 zonas, el brillo y el efecto Breathing se aplican
  correctamente. El slider de brillo usa pasos de 10: al 10 % el hardware lee
  `0x19` por canal.
- **Fans:** "Manual" a 30/30 lleva los fans a ~5454/5555 RPM; "Auto" vuelve a
  `fan_speed 0,0`.
- **Modo 0:** `four_zone_mode` sigue reportando `0,0,0` para el color (el EC lo
  guarda por zona); la GUI usa `per_zone_mode`, que sí devuelve el color real.

### Arreglo: la GUI escribía `usb_charging` al iniciar

Al refrescar los ajustes, `ApplySettingsToUI()` asignaba `SelectedIndex` al
`ComboBox` de USB charging. Eso disparaba `SelectionChanged`, que reenviaba
`set_usb_charging` al daemon con el valor leído del firmware (30 %). La GUI no
debía escribir hardware solo por abrirse.

El arreglo añade un flag `_suppressUsbChargingWrite` alrededor de la asignación
inicial. Verificado: tras recompilar y reiniciar la GUI, el log del daemon solo
recibe `get_supported_features` y `get_all_settings`; no aparece ningún `set_*`.

### `backlight_timeout`

El driver devuelve `-1` porque la respuesta del firmware no coincide con los
valores conocidos (`0x1E0000080000` / `0x80000`). No se usa desde la GUI.

## 12. Instalación (Fase 3)

El instalador de este fork es `scripts/local-setup.sh` v0.9.1. Acepta el layout
del repositorio (`driver/`, `DAMM-Daemon/`) y también el de un paquete de
release (`Linuwu-Sense/`, `DAMX-Daemon/`, `DAMX-GUI/`).

```zsh
sudo ./scripts/local-setup.sh --install --yes             # instalación completa
sudo ./scripts/local-setup.sh --install-no-drivers --yes  # solo daemon + GUI
sudo ./scripts/local-setup.sh --update --yes              # conserva la config
sudo ./scripts/local-setup.sh --uninstall --yes           # restaura acer_wmi
sudo ./scripts/local-setup.sh --status
```

Durante la instalación:

- **Firma:** reutiliza la MOK inscrita (`/var/lib/damx/secureboot/MOK.der` o
  `DAMX-MOK.der`) comparando su huella SHA-1 con `mokutil --list-enrolled`.
  Si no hay ninguna, genera una y programa la inscripción (requiere reiniciar).
- **Módulo:** compila, firma y llama a `make install`. El target `install` ya no
  depende de `all`, por lo que no reenlaza el `.ko` firmado.
- **Daemon:** se ejecuta desde `/opt/damx/daemon/DAMX-Daemon.py` con
  `/usr/bin/python3`, como `damx-daemon.service` (`After=linuwu_sense.service`).
  La config `/etc/DAMX_Daemon/config.ini` se conserva en `--update`.
- **GUI:** se copia desde `DivAcerManagerMax/bin/Release/net9.0` (o se compila
  si hay SDK). El lanzador `/usr/local/bin/DAMX` añade `~/.dotnet` al `PATH`
  cuando el runtime no está en la ruta del sistema.
- **Permisos:** `driver/Makefile` crea el grupo `linuwu_sense` y aplica
  `tmpfiles.d` con modo `0660` a los atributos sysfs.

Problema encontrado y corregido durante la fase: el instalador upstream buscaba
`DAMX-Daemon/`, pero este fork usa `DAMM-Daemon/`; el daemon no se instalaba.
Ahora detecta cualquiera de los dos y acepta el binario PyInstaller o los `.py`.

Verificado tras reiniciar: `linuwu_sense` cargado y firmado, `damx-daemon.service`
activo, `/var/run/DAMX.sock` presente y GUI operativa desde `/opt/damx/gui`.
Evidencias en `docs/evidence/2026-12-13/12-14-*` y `13-phase3-install.log.txt`.

## 13. Suspensión y actualización de kernel (Fase 4)

### Suspensión S3

Probado `systemctl suspend` con el daemon y la GUI en ejecución (kernel
`6.12.121+deb13-amd64`). Entrada a S3 a las 16:32:51 y salida a las 16:32:53.

- El daemon **no reinicia**: mismo `MainPID` antes y después.
- El socket `/var/run/DAMX.sock`, el perfil `balanced`, el RGB blanco
  (`ffffff,…,100`) y los fans (`0,0`) se conservan.
- El teclado mantiene color y brillo tras reanudar (confirmado visualmente).
- La GUI reconecta y vuelve a mostrar datos en vivo.
- `linuwu_sense` solo registra consultas informativas en `dmesg`.

**Avisos de NVIDIA:** durante el resume aparecen `WARNING` en
`nvidia-drm-drv.c:1220` (`nv_drm_revoke_modeset_permission`), del driver
NVIDIA 550.163.01. Son ajenos a DAMX y no afectan a `linuwu_sense`.

**Hibernación:** restringida por el lockdown de Secure Boot; no se usa. La
suspensión S3 sí funciona.

Evidencias: `docs/evidence/2026-12-13/15-gui-after-resume.png` y
`16-phase4-suspend-resume.txt`.

### Actualización de kernel

En la Fase 4, antes de añadir DKMS (sección 14), el módulo se instalaba por
kernel (`/lib/modules/$(uname -r)/...`): tras un kernel nuevo el módulo no
existía y `linuwu_sense.service` fallaba al hacer `modprobe`. El daemon seguía
activo pero sin features (`available_features: []`, `laptop_type: UNKNOWN`).

Procedimiento tras actualizar el kernel:

```zsh
cd ~/Desktop/DAMX/Div-Acer-Manager-Max_NitroAN515-58
sudo ./scripts/local-setup.sh --install --yes
```

El instalador reutiliza la MOK inscrita, compila y firma el módulo contra el
kernel en ejecución, lo instala y levanta los servicios. Verificado arrancando
en `6.12.118` (sin módulo) y ejecutando `--install`: módulo firmado, servicios
activos, 8 features y GUI operativa.

Al volver al kernel anterior (`6.12.121`) **no hace falta reinstalar**: su
`.ko` sigue en `/lib/modules` y los servicios arrancan solos.

Evidencias: `docs/evidence/2026-12-13/17-22-*`.

> **Fase 5 (completada):** empaquetar el módulo con DKMS para que se
> reconstruya y firme automáticamente en cada cambio de kernel, sin ejecutar
> el instalador. Ver sección 14.

## 14. DKMS (Fase 5)

El módulo se empaqueta con DKMS como `linuwu_sense/25.701`:

- `driver/dkms.conf` declara `AUTOINSTALL="yes"`: al instalar un kernel nuevo,
  `dkms autoinstall` reconstruye el módulo automáticamente para ese kernel.
- `MAKE[0]="make KVER=${kernelver}"` compila contra el kernel destino.
- `POST_BUILD="dkms-sign.sh ${kernelver} src/linuwu_sense.ko"` firma la copia
  que DKMS guarda (`.ko.xz`, `.ko.gz` o `.ko.zst`): descomprime, añade la firma
  con la MOK DAMX inscrita de `/var/lib/damx/secureboot/` y recomprime.
- DKMS firma antes con su clave (`/var/lib/dkms/mok.key`); `modinfo -F signer`
  muestra la última firma añadida, que es la de DAMX.
- `scripts/local-setup.sh` usa DKMS si está instalado y el kernel no es LLVM;
  si no, conserva el flujo `make` + firma. `--status` muestra `dkms status`.
- `driver/Makefile`: `install` = `install-module` + `config`; `config` hace
  `rmmod linuwu_sense` y `rmmod acer_wmi` antes de `modprobe` para evitar
  `EIO`. `uninstall` elimina el paquete DKMS y `/usr/src/linuwu_sense-25.701`.

Probado en hardware (2026-12-16):

- Instalación `--install --yes` con DKMS en `6.12.121`: hook
  `dkms-sign: signed linuwu_sense.ko.xz ... with MOK.der`, módulo cargado desde
  `updates/dkms/linuwu_sense.ko.xz`, firmante `DAMX-AN515-58 Module Signing`,
  servicios activos y daemon con 8 features.
- Kernel `6.12.122+deb13-amd64` instalado por Debian: DKMS lo reconstruyó,
  firmó e instaló para 122; un reinicio normal cargó módulo, servicios, socket
  y GUI **sin ejecutar el instalador**.
- Última instalación completa con el hook final sobre 122: salida 0.
- La instalación recrea el paquete DKMS para el kernel en ejecución; después se
  reconstruyó la entrada de `6.12.121` con
  `sudo dkms install linuwu_sense/25.701 -k 6.12.121+deb13-amd64` para conservar
  ese kernel como fallback, también firmado por DAMX.

Evidencias: `docs/evidence/2026-12-16/01-05-*`.

## 15. Funciones opcionales (Fase 6)

Probadas el 2026-12-16 en `6.12.122` desde el daemon (mismo socket que usa la
GUI) y desde la GUI instalada, restaurando el estado al terminar:

- **`usb_charging`:** roundtrip `0`/`10`/`20`/`30` vía daemon y cambio
  30 → 20 → 30 desde la GUI; sysfs refleja cada valor. Se restauró a `30`.
  No se midió el efecto con el portátil apagado.
- **`battery_limiter`:** alternado `1 → 0 → 1` desde la GUI y el daemon; sysfs
  refleja el estado. Se mantiene la limitación conocida: en BIOS ≥ V2.19 el
  firmware acepta la orden pero no está verificado que aplique el límite del
  80 % (en la prueba corta: AC conectado, batería al 89 %, `Not charging`).
- **`backlight_timeout`:** alternado `1 ↔ 0` desde la GUI y el daemon; tras
  escribir, sysfs lee `1` o `0` correctamente. Al arrancar puede devolver `-1`
  hasta el primer write. Queda desactivado (`0`); no se midió el apagado físico
  a los 30 s.
- **`battery_calibration`:** no ejecutada por riesgo de ciclo de descarga/carga;
  feature detectada, estado `0`, controles visibles y Stop deshabilitado.

Evidencias: `docs/evidence/2026-12-16/06-phase6-optional-features.txt` y
`07-11-gui-*.png`.

## 16. Cierre y release (Fase 7)

El fork queda cerrado como release `v0.5.2-an515-58.1` (base DAMX-Daemon
`0.5.2`, DKMS `linuwu_sense/25.701`, fecha 2026-12-16), con las fases 0–6
verificadas en hardware y las limitaciones de firmware documentadas.

- Estado de cierre: `docs/RELEASE.md`.
- Notas para GitHub: `docs/releases/v0.5.2-an515-58.1.md`.
- Evidencias: `docs/EVIDENCE.md` y `docs/TEST-MATRIX.md`.
- Publicación: tag anotado `v0.5.2-an515-58.1` sobre `main` tras mergear la PR
  de cierre y release en GitHub desde ese tag.
