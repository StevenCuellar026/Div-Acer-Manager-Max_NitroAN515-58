# Evidencias del proyecto

Registro reproducible de lo que se prueba en el Acer Nitro AN515-58.

## Estructura

```text
docs/evidence/
└── YYYY-MM-DD/
    ├── 00-baseline.txt      # hardware, kernel, drivers, estado inicial
    ├── 01-driver.txt        # compilación, firma, carga del módulo
    ├── 02-fans.txt          # pruebas de ventiladores
    ├── 03-profiles.txt      # pruebas de perfiles térmicos
    ├── 04-rgb.md            # comandos + resultado + fotos/vídeo
    ├── NN-gui-*.png         # capturas de la GUI (solo la ventana)
    └── NN-*.txt             # log del daemon y salidas de sysfs
```

## Reglas

1. **Nunca** subir claves MOK (`MOK.priv`, `MOK.der`), contraseñas ni tokens.
2. No incluir números de serie, UUIDs de disco ni MACs.
3. Cada prueba debe indicar: fecha, comando ejecutado, salida y resultado.
4. El RGB se demuestra con **foto o vídeo**; una captura de pantalla no basta.
5. Si una prueba falla, se guarda igual: el fallo también es evidencia.

## Cómo capturar una prueba

```zsh
mkdir -p docs/evidence/$(date +%F)
{
  print -- "== Fecha =="; date
  print -- "== Kernel =="; uname -r
  print -- "== Comando =="; print -- '<comando ejecutado>'
  print -- "== Salida =="
} > docs/evidence/$(date +%F)/02-fans.txt 2>&1
```

Para capturar la salida de un comando con `sudo` sin perderla:

```zsh
print 100,100 | sudo tee "$BASE/nitro_sense/fan_speed" 2>&1 | tee -a docs/evidence/$(date +%F)/02-fans.txt
```

## Índice

| Fecha | Archivo | Contenido | Resultado |
|---|---|---|---|
| 2026-12-11 | `2026-12-11/00-baseline.txt` | Equipo, BIOS, kernel, `acer_wmi`, perfil `balanced`, sin LEDs | Línea base registrada |
| 2026-12-11 | `2026-12-11/01-driver-build.txt` | Compilación limpia del driver parcheado en 6.12.121 | `linuwu_sense.ko` generado |
| 2026-12-11 | `2026-12-11/02-rgb-driver-build.txt` | Compilación con el protocolo RGB alternativo del AN515-58 | `linuwu_sense.ko` generado |
| 2026-12-11 | `2026-12-11/03-mok-sign.txt` | Firma MOK del módulo | `PKCS#7`, SHA-256, firmante DAMX |
| 2026-12-11 | `2026-12-11/04-module-load.txt` | Primer intento de carga | Rechazado: el `.ko` había perdido la firma |
| 2026-12-11 | `2026-12-11/05-module-load-retry.txt` | Firma + carga con Secure Boot | Módulo cargado; quirk y sysfs correctos |
| 2026-12-11 | `2026-12-11/06-rgb-static.txt` | RGB estático de 4 zonas | ✅ rojo/verde/azul/blanco |
| 2026-12-11 | `2026-12-11/07-rgb-dynamic.txt` + `07-rgb-dynamic.mp4` | Efectos dinámicos 0–7 y brillo | 1–6 ✅, 0 y 7 ❌, vídeo adjunto |
| 2026-12-11 | `2026-12-11/08-rgb-static-fix.txt` | Arreglo del modo 0 y restauración tras recarga | ✅ color uniforme y estado restaurado |
| 2026-12-11 | `2026-12-11/09-rgb-mode7-guard.txt` | Rechazo del modo 7 | ✅ `-EOPNOTSUPP`, teclado intacto |
| 2026-12-11 | `2026-12-11/10-fans-profiles-brightness.txt` | Fans, perfiles y brillo | ✅ 8000 RPM, brillo 20/100, perfiles |
| 2026-12-13 | `2026-12-13/00-gui-dashboard.png` | GUI: CPU/GPU, temperaturas, RPM y batería en vivo | ✅ datos reales |
| 2026-12-13 | `2026-12-13/01-gui-power-performance.png` | GUI: perfiles y control de fans | ✅ `balanced` y `Auto` |
| 2026-12-13 | `2026-12-13/02-gui-battery-controls.png` | GUI: calibración, límite de batería y USB PD | ✅ controles visibles |
| 2026-12-13 | `2026-12-13/03-gui-keyboard-lighting.png` | GUI: 4 zonas y brillo | ✅ `FF0000/00FF00/0000FF/FFFFFF` |
| 2026-12-13 | `2026-12-13/04-gui-system-settings.png` | GUI: modelo, features, versiones | ✅ 8 features detectadas |
| 2026-12-13 | `2026-12-13/05-gui-profile-performance.png` | Cambio de perfil desde la GUI | ✅ sysfs `balanced-performance` |
| 2026-12-13 | `2026-12-13/06-gui-brightness-10.png` | Brillo al 10 % desde la GUI | ✅ `0x19` por canal |
| 2026-12-13 | `2026-12-13/07-gui-effect-breathing.png` | Efecto Breathing desde la GUI | ✅ `four_zone_mode 1,5,100,...` |
| 2026-12-13 | `2026-12-13/08-gui-static-restored.png` | RGB estático restaurado | ✅ 4 zonas y brillo 100 % |
| 2026-12-13 | `2026-12-13/09-gui-fan-manual-30.png` | Fans manuales 30/30 desde la GUI | ✅ 5454/5555 RPM |
| 2026-12-13 | `2026-12-13/10-gui-fan-auto-restored.png` | Vuelta a fans automáticos | ✅ `fan_speed 0,0` |
| 2026-12-13 | `2026-12-13/11-daemon-gui-commands.txt` | Log del daemon con cada comando de la GUI y lecturas sysfs | ✅ GUI→daemon→driver |
| 2026-12-13 | `2026-12-13/` (log) | Arreglo del `set_usb_charging` al iniciar la GUI | ✅ ya no escribe al refrescar |
| 2026-12-13 | `2026-12-13/12-gui-installed-post-reboot.png` | GUI abierta desde `/opt/damx/gui` tras reiniciar | ✅ datos reales |
| 2026-12-13 | `2026-12-13/13-phase3-install.log.txt` | Instalador v0.9.1: `--install-no-drivers` (daemon + GUI) | ✅ salida 0 |
| 2026-12-13 | `2026-12-13/14-phase3-post-reboot.txt` | Módulo, servicios, socket, daemon y permisos tras reiniciar | ✅ arranque automático |
| 2026-12-13 | `2026-12-13/15-gui-after-resume.png` | GUI con datos en vivo tras reanudar de S3 | ✅ reconectó al daemon |
| 2026-12-13 | `2026-12-13/16-phase4-suspend-resume.txt` | Suspensión S3 y reanudación: servicios, PID del daemon, socket, perfil, RGB y fans | ✅ estado intacto, daemon sin reiniciar |
| 2026-12-13 | `2026-12-13/17-phase4-kernel-118-missing.txt` | Arranque en 6.12.118 sin módulo instalado: fallo esperado | ❌ módulo ausente y servicio en error (esperado) |
| 2026-12-13 | `2026-12-13/18-phase4-kernel-118-install.log.txt` | Instalador `--install` en 6.12.118: compila, firma e instala | ✅ salida 0, MOK reutilizada |
| 2026-12-13 | `2026-12-13/19-gui-kernel-118.png` | GUI con datos reales en 6.12.118 tras instalar | ✅ 8 features, perfil y RGB correctos |
| 2026-12-13 | `2026-12-13/20-phase4-kernel-118-check.txt` | Módulo firmado, servicios, socket y daemon en 6.12.118 | ✅ todo activo |
| 2026-12-13 | `2026-12-13/21-phase4-back-to-121.txt` | Vuelta a 6.12.121 sin reinstalar: módulo y servicios intactos | ✅ arranque automático |
| 2026-12-13 | `2026-12-13/22-gui-back-121.png` | GUI tras volver a 6.12.121 | ✅ datos en vivo |
| 2026-12-16 | `2026-12-16/01-phase5-dkms-status.txt` | DKMS `linuwu_sense/25.701` en 121 y 122; hook `POST_BUILD` firma con MOK DAMX | ✅ `DAMX-AN515-58 Module Signing`, 8 features |
| 2026-12-16 | `2026-12-16/02-phase5-kernel-122-boot.txt` | Arranque en 6.12.122 tras instalar el kernel nuevo sin ejecutar el instalador | ✅ DKMS cargó el módulo y los servicios solos |
| 2026-12-16 | `2026-12-16/03-gui-kernel-122.png` | GUI en 6.12.122 con el módulo DKMS | ✅ datos reales |
| 2026-12-16 | `2026-12-16/04-phase5-final-install.log.txt` | Instalador `--install --yes` con DKMS y el hook de firma final | ✅ salida 0, `dkms-sign` y servicios activos |
| 2026-12-16 | `2026-12-16/05-phase5-dkms-121-rebuild.txt` | Reconstrucción DKMS de `6.12.121` para conservar el fallback | ✅ ambos kernels instalados y firmados por DAMX |
| 2026-12-16 | `2026-12-16/06-phase6-optional-features.txt` | Pruebas Fase 6 vía daemon y GUI: USB charging, battery limiter y backlight timeout | ✅ roundtrip sysfs/GUI y estados restaurados |
| 2026-12-16 | `2026-12-16/07-gui-optional-battery.png` | GUI Battery Controls: Battery Limit activo, USB 30 % y calibración inactiva | ✅ estados reales |
| 2026-12-16 | `2026-12-16/08-gui-optional-keyboard.png` | GUI Keyboard Lighting: Backlight Timeout desmarcado | ✅ control visible |
| 2026-12-16 | `2026-12-16/09-gui-backlight-enabled.png` | GUI: Backlight Timeout marcado → sysfs `1` | ✅ aplicado |
| 2026-12-16 | `2026-12-16/10-gui-limiter-disabled.png` | GUI: Battery Limit desmarcado → sysfs `0` | ✅ aplicado |
| 2026-12-16 | `2026-12-16/11-gui-usb-20.png` | GUI: USB charging seleccionado 20 % → sysfs `20` | ✅ aplicado y restaurado a 30 |

## Pendiente por fase

- [x] Fase 1: compilación y firma del módulo.
- [x] Fase 1: fans (auto, manual, máximo).
- [x] Fase 1: perfiles térmicos.
- [x] Fase 1: RGB 4 zonas + efectos dinámicos + brillo + vídeo.
- [x] Fase 1 (opcional): `backlight_timeout`, `battery_limiter` y `usb_charging` probados en Fase 6; calibración no ejecutada.
- [x] Fase 2: capturas de la GUI, log del daemon y control real (perfiles, RGB, brillo, efectos, fans).
- [x] Fase 2 (resto): `battery_limiter` y `usb_charging` desde la GUI en Fase 6; `battery_calibration` no ejecutada por riesgo.
- [x] Fase 3: instalador adaptado, instalación con `--install` y reinicio; el módulo y el daemon arrancan solos.
- [x] Fase 4: suspensión/reanudación (S3) y actualización de kernel con reinstalación vía `--install`.
- [x] Fase 5: empaquetado DKMS: el módulo se reconstruye, firma y carga solo al cambiar de kernel.
- [x] Fase 6 (opcionales seguras): `usb_charging`, `battery_limiter` y `backlight_timeout` vía daemon/GUI, con estados restaurados; `battery_calibration` no ejecutada por riesgo de ciclo de descarga/carga.
- [x] Fase 7: cierre documental, notas de release y preparación del tag `v0.5.2-an515-58.1` (tag y release en GitHub tras mergear la PR de cierre).
