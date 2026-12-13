# Matriz de pruebas — Acer Nitro AN515-58

Estado real del hardware y de cada función. Se actualiza al final de cada fase.

## Equipo de referencia

| Dato | Valor |
|---|---|
| Modelo | Acer Nitro AN515-58 (`Nitro AN515-58`) |
| Placa | `Jimny_ADH` |
| BIOS | V2.21 (2026-06-09) |
| Distro | Debian GNU/Linux 13 (trixie) |
| Kernel | `6.12.121+deb13-amd64` |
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

| Función | Interfaz | Línea base (`acer_wmi`) | Fase 1 (`linuwu_sense`) | Fase 2 (GUI) | Notas |
|---|---|:---:|:---:|:---:|---|
| Perfiles térmicos | `/sys/firmware/acpi/platform_profile` | ✅ | ✅ | ⬜ | Opciones: `low-power quiet balanced balanced-performance performance`. No existe `turbo`. `performance` y `balanced` se aplican y se leen de vuelta; sin cambio perceptible en reposo. |
| Fan automático | `nitro_sense/fan_speed` = `0,0` | ❌ | ✅ | ⬜ | `0,0` devuelve el control al firmware (2054/2222 RPM medidos). |
| Fan manual | `nitro_sense/fan_speed` = `CPU,GPU` | ❌ | ✅ | ⬜ | Rango 0–100. `100,100` llevó ambos fans a 8000 RPM. |
| Fan máximo | `nitro_sense/fan_speed` = `100,100` | ❌ | ✅ | ⬜ | Probado 6 s; vuelta a `0,0` correcta. |
| RGB 4 zonas (estático) | `four_zoned_kb/per_zone_mode` | ❌ | ✅ | ⬜ | Protocolo alternativo (`an515_58_rgb_fix`) probado en hardware: 4 colores y color uniforme vía `four_zone_mode` modo 0. |
| RGB efectos dinámicos | `four_zoned_kb/four_zone_mode` | ❌ | ⚠️ | ⬜ | Modos 0–6 funcionan. El modo 7 (twinkling) no lo implementa el firmware: apaga el teclado y ahora se rechaza con `-EOPNOTSUPP`. |
| Brillo del teclado | `per_zone_mode` / `four_zone_mode` | ❌ | ✅ | ⬜ | 0–100. Al 20 % el hardware lee `0x33` por zona; al 100 %, `0xff`. La restauración no duplica el brillo. |
| Timeout de retroiluminación | `nitro_sense/backlight_timeout` | ❌ | ⬜ | ⬜ | No expuesto por `acer_wmi`. |
| Battery limiter | `nitro_sense/battery_limiter` | ❌ | ⬜ | ⬜ | En BIOS ≥ V2.19 el firmware acepta la orden pero no la aplica. |
| Calibración de batería | `nitro_sense/battery_calibration` | ❌ | ⬜ | ⬜ | No usar sin supervisión. |
| USB charging | `nitro_sense/usb_charging` | ❌ | ⬜ | ⬜ | Solo con `linuwu_sense`. |
| LCD override | `nitro_sense/lcd_override` | ❌ | ⬜ | ⬜ | Requiere forzar `nitro_v4`; fuera del alcance inicial. |
| Temperaturas | `hwmon` | ✅ | ✅ | ⬜ | Lectura disponible en la línea base y con `linuwu_sense`. |
| RPM de fans | `hwmon` | ⬜ | ✅ | ⬜ | `fan1_input`/`fan2_input` en el `hwmon` del módulo. |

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
