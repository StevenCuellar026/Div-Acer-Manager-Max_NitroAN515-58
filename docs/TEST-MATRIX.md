# Matriz de pruebas — Acer Nitro AN515-58

Estado real del hardware y de cada función. Se actualiza al final de cada fase.

## Equipo de referencia

| Dato | Valor |
|---|---|
| Modelo | Acer Nitro AN515-58 (`Nitro AN515-58`) |
| Placa | `Jimny_ADH` |
| BIOS | V2.21 (2026-06-09) |
| Distro | Debian GNU/Linux 13 (trixie) |
| Kernel | `6.12.122+deb13-amd64` (y `6.12.121` con DKMS) |
| GPU | Intel UHD + NVIDIA RTX 2050 (GA107) |
| NVIDIA | 550.163.01 (DKMS) |
| Secure Boot | Activado |
| Fecha de línea base | 2026-12-11 |

## Leyenda

- ✅ Funciona
- ⚠️ Parcial o con limitaciones
- ❌ No funciona / no disponible
- ⬜ Pendiente de probar

## Matriz

| Función | Interfaz | Línea base (`acer_wmi`) | Fase 1 (`linuwu_sense`) | Fase 2 (GUI) | Fase 6 (opcional) | Notas |
|---|---|:---:|:---:|:---:|:---:|---|
| Perfiles térmicos | `/sys/firmware/acpi/platform_profile` | ✅ | ✅ | ✅ | — | Opciones: `low-power quiet balanced balanced-performance performance`. No existe `turbo`. La GUI llama `balanced-performance` al botón Performance; se aplica y se lee de vuelta. Sin cambio perceptible en reposo. |
| Fan automático | `nitro_sense/fan_speed` = `0,0` | ❌ | ✅ | ✅ | — | `0,0` devuelve el control al firmware (2054/2222 RPM medidos). El botón Auto de la GUI escribe `0,0`. |
| Fan manual | `nitro_sense/fan_speed` = `CPU,GPU` | ❌ | ✅ | ✅ | — | Rango 0–100. Por sysfs `100,100` → 8000 RPM; desde la GUI `30,30` → 5454/5555 RPM. |
| Fan máximo | `nitro_sense/fan_speed` = `100,100` | ❌ | ✅ | ⬜ | — | Probado por sysfs (8000 RPM); falta pulsar el botón Max de la GUI. |
| RGB 4 zonas (estático) | `four_zoned_kb/per_zone_mode` | ❌ | ✅ | ✅ | — | Protocolo alternativo (`an515_58_rgb_fix`): 4 colores, color uniforme y restauración desde la GUI. |
| RGB efectos dinámicos | `four_zoned_kb/four_zone_mode` | ❌ | ⚠️ | ✅ | — | Modos 0–6 funcionan; Breathing probado desde la GUI (`1,5,100,...`). El modo 7 (twinkling) no lo implementa el firmware: se rechaza con `-EOPNOTSUPP`. |
| Brillo del teclado | `per_zone_mode` / `four_zone_mode` | ❌ | ✅ | ✅ | — | 0–100. Al 20 % el hardware lee `0x33`; al 100 %, `0xff`; desde la GUI al 10 % lee `0x19` (pasos de 10). |
| Timeout de retroiluminación | `nitro_sense/backlight_timeout` | ❌ | ⬜ | ⬜ | ⚠️ | Fase 6: GUI y sysfs escriben `0`/`1` y leen el valor tras escribir; al arrancar puede devolver `-1` (respuesta no reconocida hasta el primer write). No se midió el apagado físico a los 30 s. |
| Battery limiter | `nitro_sense/battery_limiter` | ❌ | ⬜ | ⬜ | ⚠️ | Fase 6: GUI y sysfs aceptan `0`/`1` y reflejan el estado. En BIOS ≥ V2.19 el firmware acepta la orden pero no está verificado que aplique el límite del 80 % (limitación conocida). |
| Calibración de batería | `nitro_sense/battery_calibration` | ❌ | ⬜ | ⬜ | ⬜ | Fase 6: feature detectada y controles visibles (`Not calibrating`, Stop deshabilitado); no ejecutada por riesgo de ciclo de descarga/carga. No usar sin supervisión. |
| USB charging | `nitro_sense/usb_charging` | ❌ | ⬜ | ⬜ | ✅ | Fase 6: probado 0/10/20/30 % vía daemon y 30→20→30 desde la GUI; sysfs refleja el valor y se restauró 30 %. Efecto con el portátil apagado no medido. La GUI lee el valor del firmware y no lo reescribe al iniciar. |
| LCD override | `nitro_sense/lcd_override` | ❌ | ⬜ | ⬜ | — | Requiere forzar `nitro_v4`; fuera del alcance inicial. |
| Temperaturas | `hwmon` | ✅ | ✅ | ✅ | — | Lectura disponible en la línea base y con `linuwu_sense`; el dashboard muestra CPU/GPU/sistema en vivo. |
| RPM de fans | `hwmon` | ⬜ | ✅ | ✅ | — | `fan1_input`/`fan2_input` en el `hwmon` del módulo; visibles en el dashboard. |

## Protocolo de prueba

### 1. Fans

```zsh
BASE=/sys/module/linuwu_sense/drivers/platform:acer-wmi/acer-wmi
cat "$BASE/nitro_sense/fan_speed"
print 100,100 | sudo tee "$BASE/nitro_sense/fan_speed"
sleep 5
print 0,0 | sudo tee "$BASE/nitro_sense/fan_speed"
```

- Confirmar cambio audible/medible.
- **Siempre** volver a `0,0` (automático) al terminar.
- No dejar los fans en 0 % manual.

### 2. Perfiles térmicos

```zsh
cat /sys/firmware/acpi/platform_profile_choices
print performance | sudo tee /sys/firmware/acpi/platform_profile
cat /sys/firmware/acpi/platform_profile
print balanced | sudo tee /sys/firmware/acpi/platform_profile
```

### 3. RGB

```zsh
BASE=/sys/module/linuwu_sense/drivers/platform:acer-wmi/acer-wmi
print ff0000,00ff00,0000ff,ffffff,100 | sudo tee "$BASE/four_zoned_kb/per_zone_mode"
print 3,5,80,2,0,255,255 | sudo tee "$BASE/four_zoned_kb/four_zone_mode"
```

Recuperación si el teclado queda apagado:

```zsh
print 3,5,100,2,255,0,255 | sudo tee "$BASE/four_zoned_kb/four_zone_mode"
```

Comprobaciones del protocolo alternativo del AN515-58:

- `per_zone_mode` debe encender las cuatro zonas al instante, no apagarlas.
- El brillo se aplica por zona en el propio RGB; no debe hacer falta un segundo ajuste.
- `four_zone_mode` con `mode=0` replica el color en las cuatro zonas con el protocolo alternativo (la ruta estándar apaga el teclado en este modelo).
- El modo 7 (twinkling) no está implementado por el firmware del AN515-58: se rechaza con `-EOPNOTSUPP` y deja la iluminación actual en vez de apagarla.
- Tras `sudo rmmod linuwu_sense` y volver a cargar, el estado guardado en `/etc/four_zone_kb_state` debe restaurar el mismo color y brillo (sin oscurecerse).
- Si falla, revisar `sudo dmesg | grep -E 'linuwu_sense|AN515-58|RGB'` y adjuntar la salida como evidencia.

### 4. Diagnóstico

```zsh
sudo dmesg | tail -100
sudo journalctl -u damx-daemon --no-pager | tail -100
```

### 5. GUI y daemon (Fase 2)

```zsh
sudo pkill -f '[D]AMX-Daemon[.]py'
sudo -b sh -c 'exec python3 ~/Desktop/DAMX/Div-Acer-Manager-Max_NitroAN515-58/DAMM-Daemon/DAMX-Daemon.py -v > /tmp/opencode/damx-daemon.log 2>&1'
sleep 3
cd ~/Desktop/DAMX/Div-Acer-Manager-Max_NitroAN515-58/DivAcerManagerMax/bin/Release/net9.0
./DivAcerManagerMax
```

- Capturar **solo la ventana de DAMX**, no la pantalla completa.
- Al abrir, el log solo debe mostrar `get_supported_features` y `get_all_settings`;
  ningún comando `set_*` (la GUI no debe escribir hardware al iniciar).
- Probar perfil, brillo, efecto y fans desde la GUI y confirmar el cambio en sysfs.
- Adjuntar el log del daemon como `NN-daemon-gui-commands.txt`.

### 6. Instalador (Fase 3)

```zsh
cd ~/Desktop/DAMX/Div-Acer-Manager-Max_NitroAN515-58
sudo ./scripts/local-setup.sh --install --yes             # driver + daemon + GUI
sudo ./scripts/local-setup.sh --install-no-drivers --yes  # solo daemon + GUI
sudo ./scripts/local-setup.sh --status
```

- El instalador reutiliza la MOK ya inscrita en `/var/lib/damx/secureboot/`
  (`MOK.der` o `DAMX-MOK.der`) y verifica la huella SHA-1 real.
- El target `install` del `Makefile` ya no depende de `all`, así que no
  reenlaza ni quita la firma al `.ko` que acaba de firmarse.
- `damx-daemon.service` declara `After=linuwu_sense.service`, de modo que el
  socket solo se crea cuando el módulo está cargado.
- La primera ejecución creó el módulo y la GUI, pero el daemon falló porque el
  instalador buscaba `DAMX-Daemon/` y este fork usa `DAMM-Daemon/`. Corregido:
  acepta ambos nombres.
- Tras reiniciar: `linuwu_sense` cargado, `damx-daemon.service` activo y
  `/var/run/DAMX.sock` presente sin intervención manual.

### 7. Suspensión y cambio de kernel (Fase 4)

Suspensión S3:

```zsh
systemctl suspend
# al despertar:
systemctl is-active linuwu_sense.service damx-daemon.service
ls -l /var/run/DAMX.sock
cat /sys/firmware/acpi/platform_profile
```

- El daemon **no debe reiniciar** (`MainPID` igual antes y después).
- El socket, el perfil, el RGB y los fans deben conservarse.
- Confirmar visualmente que el teclado mantiene color y brillo (el EC puede apagarlo).
- Revisar `dmesg` para descartar errores de `linuwu_sense`; los avisos de
  `nvidia_drm` 550 durante el resume son ajenos a DAMX.

Cambio/actualización de kernel:

```zsh
uname -r                                  # kernel nuevo, sin módulo
modinfo linuwu_sense                      # debe fallar: módulo ausente
systemctl is-active linuwu_sense.service  # failed (esperado)
cd ~/Desktop/DAMX/Div-Acer-Manager-Max_NitroAN515-58
sudo ./scripts/local-setup.sh --install --yes
```

- Tras el instalador: módulo firmado para el kernel nuevo, servicios activos,
  daemon con las 8 features y GUI operativa.
- Al volver al kernel anterior **no hace falta reinstalar**: su `.ko` sigue en
  `/lib/modules` y los servicios arrancan solos.
- En la Fase 4 (antes de DKMS) había que repetir `--install` después de cada
  actualización de kernel.

### 8. DKMS y cambio de kernel (Fase 5)

```zsh
uname -r
dkms status linuwu_sense
modinfo -n linuwu_sense
modinfo -F signer linuwu_sense
systemctl is-active linuwu_sense.service damx-daemon.service
sudo ./scripts/local-setup.sh --status
```

- El instalador usa DKMS si está instalado y el kernel no es LLVM: deja el
  paquete `linuwu_sense/25.701` en `/usr/src/linuwu_sense-25.701` y el módulo
  en `/lib/modules/<kernel>/updates/dkms/linuwu_sense.ko.xz`.
- `POST_BUILD` (`driver/dkms-sign.sh`) firma la copia guardada por DKMS con la
  MOK DAMX inscrita; `modinfo -F signer` debe mostrar
  `DAMX-AN515-58 Module Signing` (SHA-256).
- Tras instalar un kernel nuevo, DKMS lo reconstruye y firma solo: reiniciar en
  el kernel nuevo y comprobar lo anterior **sin ejecutar el instalador**.
- Si el instalador recrea el paquete DKMS para el kernel en ejecución y se
  quiere conservar otro kernel como fallback:
  `sudo dkms install linuwu_sense/25.701 -k <kernel>`.

### 9. Funciones opcionales (Fase 6)

```zsh
BASE=/sys/module/linuwu_sense/drivers/platform:acer-wmi/acer-wmi/nitro_sense
for f in usb_charging battery_limiter battery_calibration backlight_timeout; do
  print "$f = $(cat "$BASE/$f")"
done
cat /sys/class/power_supply/BAT1/capacity
cat /sys/class/power_supply/BAT1/status
```

- Probar desde la GUI (`Battery Controls` y `Keyboard Lighting`) y confirmar el
  valor en sysfs tras cada cambio; restaurar el estado inicial al terminar.
- **USB charging:** niveles `0`, `10`, `20`, `30`; el selector de la GUI cambia
  el valor (probado 30 → 20 → 30) y sysfs lo refleja.
- **Battery limiter:** alternar `0`/`1`; el firmware puede aceptar la orden sin
  aplicar el límite del 80 % (limitación de BIOS ≥ V2.19).
- **Backlight timeout:** alternar `0`/`1`; tras el primer write la lectura
  devuelve `0`/`1` (al arrancar puede mostrar `-1`).
- **Battery calibration:** no ejecutar sin supervisión; inicia un ciclo de
  descarga/carga. Dejar documentado el estado (`0`, `Not calibrating`) y no
  pulsar Start.

### 10. Verificación final y release (Fase 7)

```zsh
uname -r
dkms status linuwu_sense
modinfo -F signer linuwu_sense
systemctl is-active linuwu_sense.service damx-daemon.service
git ls-remote --tags origin | grep v0.5.2-an515-58.1
```

- Estado final esperado: módulo cargado desde `updates/dkms`, firmado por
  `DAMX-AN515-58 Module Signing`, servicios activos y socket presente.
- El cierre documental y los pasos de publicación del tag/release están en
  `docs/RELEASE.md`; las notas para GitHub en
  `docs/releases/v0.5.2-an515-58.1.md`.

## Registro de resultados

| Fecha | Fase | Resultado | Evidencia |
|---|---|---|---|
| 2026-12-11 | Línea base | `acer_wmi`, perfil `balanced`, sin LEDs de teclado | `docs/evidence/2026-12-11/00-baseline.txt` |
| 2026-12-11 | Fase 0 | Driver parcheado compila en 6.12.121 | `docs/evidence/2026-12-11/01-driver-build.txt` |
| 2026-12-11 | Fase 1 (código) | Protocolo RGB alternativo del AN515-58 compila (`an515_58_rgb_fix`) | `docs/evidence/2026-12-11/02-rgb-driver-build.txt` |
| 2026-12-11 | Fase 1 (firma) | Clave MOK inscrita y módulo firmado (`PKCS#7`, SHA-256) | `docs/evidence/2026-12-11/03-mok-sign.txt` |
| 2026-12-11 | Fase 1 (carga) | Primer intento rechazado por Secure Boot (`.ko` recompilado sin firmar) | `docs/evidence/2026-12-11/04-module-load.txt` |
| 2026-12-11 | Fase 1 (carga) | Módulo cargado con Secure Boot; quirk y sysfs correctos | `docs/evidence/2026-12-11/05-module-load-retry.txt` |
| 2026-12-11 | Fase 1 (RGB) | RGB estático de 4 zonas enciende correctamente | `docs/evidence/2026-12-11/06-rgb-static.txt` |
| 2026-12-11 | Fase 1 (RGB) | Efectos 1–6 OK; 0 y 7 fallan (el 7 apaga el teclado) | `docs/evidence/2026-12-11/07-rgb-dynamic.txt` + `07-rgb-dynamic.mp4` |
| 2026-12-11 | Fase 1 (RGB) | Arreglo de M0 (color uniforme) y restauración tras recarga | `docs/evidence/2026-12-11/08-rgb-static-fix.txt` |
| 2026-12-11 | Fase 1 (RGB) | Modo 7 rechazado con `-EOPNOTSUPP`; el teclado queda intacto | `docs/evidence/2026-12-11/09-rgb-mode7-guard.txt` |
| 2026-12-11 | Fase 1 (fans/perfiles/brillo) | Fans 8000 RPM y vuelta a automático; brillo 20/100; perfiles aplicados | `docs/evidence/2026-12-11/10-fans-profiles-brightness.txt` |
| 2026-12-13 | Fase 2 (GUI) | Dashboard y las 5 secciones con datos reales; 8 features detectadas | `docs/evidence/2026-12-13/00-04-gui-*.png` |
| 2026-12-13 | Fase 2 (perfil) | `Performance` desde la GUI → sysfs `balanced-performance`; restaurado | `docs/evidence/2026-12-13/05-gui-profile-performance.png` + `11-daemon-gui-commands.txt` |
| 2026-12-13 | Fase 2 (RGB) | Brillo 10 %, efecto Breathing y restauración estática | `docs/evidence/2026-12-13/06-08-gui-*.png` + `11-daemon-gui-commands.txt` |
| 2026-12-13 | Fase 2 (fans) | `30,30` → 5454/5555 RPM y vuelta a `0,0` (Auto) | `docs/evidence/2026-12-13/09-10-gui-*.png` + `11-daemon-gui-commands.txt` |
| 2026-12-13 | Fase 2 (arreglo) | La GUI reescribía `usb_charging` al iniciar; corregido y verificado sin `set_*` al abrir | `docs/evidence/2026-12-13/11-daemon-gui-commands.txt` |
| 2026-12-13 | Fase 3 (instalador) | `--install` firmó el módulo, instaló daemon y GUI; el daemon falló por el nombre `DAMM-Daemon/` y se corrigió | `docs/evidence/2026-12-13/13-phase3-install.log.txt` |
| 2026-12-13 | Fase 3 (reinicio) | Módulo y daemon arrancan solos; socket listo; GUI abre desde `/opt/damx/gui` | `docs/evidence/2026-12-13/12-gui-installed-post-reboot.png` + `14-phase3-post-reboot.txt` |
| 2026-12-13 | Fase 4 (S3) | Suspensión y reanudación: daemon sin reiniciar (PID 10308), socket/perfil/RGB/fans intactos, teclado blanco conservado | `docs/evidence/2026-12-13/15-gui-after-resume.png` + `16-phase4-suspend-resume.txt` |
| 2026-12-13 | Fase 4 (kernel) | Arranque en 6.12.118 sin módulo: `linuwu_sense.service` failed, daemon sin features (fallo esperado) | `docs/evidence/2026-12-13/17-phase4-kernel-118-missing.txt` |
| 2026-12-13 | Fase 4 (kernel) | `--install` en 6.12.118: módulo compilado/firmado, servicios activos, 8 features y GUI operativa | `docs/evidence/2026-12-13/18-phase4-kernel-118-install.log.txt` + `19-gui-kernel-118.png` + `20-phase4-kernel-118-check.txt` |
| 2026-12-13 | Fase 4 (kernel) | Vuelta a 6.12.121 sin reinstalar: módulo firmado intacto y servicios automáticos | `docs/evidence/2026-12-13/21-phase4-back-to-121.txt` + `22-gui-back-121.png` |
| 2026-12-16 | Fase 5 (DKMS) | `dkms.conf` + `POST_BUILD` firma la copia `.ko.xz` con MOK DAMX; `--install --yes` instala y configura vía DKMS | `docs/evidence/2026-12-16/01-phase5-dkms-status.txt` + `04-phase5-final-install.log.txt` |
| 2026-12-16 | Fase 5 (kernel 122) | Kernel `6.12.122` instalado por Debian: DKMS reconstruyó/firmó; el arranque cargó módulo, servicios, daemon y GUI sin instalador | `docs/evidence/2026-12-16/02-phase5-kernel-122-boot.txt` + `03-gui-kernel-122.png` |
| 2026-12-16 | Fase 5 (fallback 121) | Reconstruida la entrada DKMS de `6.12.121`; ambos kernels quedan instalados y firmados por DAMX | `docs/evidence/2026-12-16/05-phase5-dkms-121-rebuild.txt` |
| 2026-12-16 | Fase 6 (daemon/sysfs) | `usb_charging` 0/10/20/30 y `battery_limiter` 0/1 con roundtrip sysfs; `backlight_timeout` 0↔1 y `battery_calibration` no ejecutada | `docs/evidence/2026-12-16/06-phase6-optional-features.txt` |
| 2026-12-16 | Fase 6 (GUI) | GUI: Battery Limit, USB 30→20→30 y Backlight Timeout 0↔1 reflejados en sysfs; estados restaurados | `docs/evidence/2026-12-16/07-11-gui-*.png` + `06-phase6-optional-features.txt` |
| 2026-12-16 | Fase 7 (cierre) | Documentación de cierre, notas de release y checklist para publicar `v0.5.2-an515-58.1` | `docs/RELEASE.md` + `docs/releases/v0.5.2-an515-58.1.md` |
