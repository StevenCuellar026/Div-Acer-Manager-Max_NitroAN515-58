# Cierre y release — Acer Nitro AN515-58

Documento de cierre del fork personal de DAMX para el Acer Nitro AN515-58
(Debian 13, Secure Boot) y guía para publicar la release en GitHub.

## Versión

| Dato | Valor |
|---|---|
| Tag propuesto | `v0.5.2-an515-58.1` |
| Base | `main` tras mergear la PR de cierre (merge commit) |
| Fecha | 2026-12-16 |
| DAMX-Daemon | `0.5.2` |
| Linuwu-Sense | `25.701` (DKMS `linuwu_sense/25.701`) |
| Notas de release | `docs/releases/v0.5.2-an515-58.1.md` |

## Estado de cierre

Fases 0–6 completadas y verificadas en hardware sobre el Acer Nitro AN515-58:

- **Fase 1:** driver `linuwu_sense` parcheado, protocolo RGB alternativo de 4
  zonas (`an515_58_rgb_fix`), fans, perfiles térmicos, brillo y efectos; modo 7
  rechazado con `-EOPNOTSUPP`.
- **Fase 2:** daemon y GUI operativos; 8 features detectadas; controles de
  perfil, RGB, brillo, efectos y fans verificados; la GUI no escribe
  `usb_charging` al iniciar.
- **Fase 3:** instalador adaptado al layout del fork (`driver/`,
  `DAMM-Daemon/`, GUI desde `bin/Release/net9.0`), con reutilización de MOK
  inscrita por huella SHA-1 y arranque automático de servicios.
- **Fase 4:** suspensión S3 con daemon sin reiniciar y estado intacto;
  actualización de kernel documentada (en esa fase requería `--install`).
- **Fase 5:** DKMS con `AUTOINSTALL="yes"` y `POST_BUILD` que firma la copia
  `.ko.xz` con la MOK DAMX; kernel `6.12.122` arrancó con módulo, servicios,
  socket y GUI **sin ejecutar el instalador**; fallback `6.12.121` reconstruido
  y firmado.
- **Fase 6:** `usb_charging` (0/10/20/30 %), `battery_limiter` (0/1) y
  `backlight_timeout` (0/1) probados vía daemon y GUI, con estados restaurados;
  `battery_calibration` no ejecutada por riesgo de ciclo de descarga/carga.
- **Fase 7:** cierre documental, notas de release y publicación del tag/release.

## Verificación final en el equipo de referencia

```zsh
uname -r
dkms status linuwu_sense
modinfo -n linuwu_sense
modinfo -F signer linuwu_sense
systemctl is-active linuwu_sense.service damx-daemon.service
ls -l /var/run/DAMX.sock
cat /sys/firmware/acpi/platform_profile
```

Resultado esperado en el equipo de referencia: kernel `6.12.122+deb13-amd64`,
`linuwu_sense/25.701` instalado para `6.12.121` y `6.12.122`, módulo cargado
desde `updates/dkms/linuwu_sense.ko.xz`, firmante
`DAMX-AN515-58 Module Signing` (SHA-256), ambos servicios `active` y socket
presente.

Evidencias completas: `docs/EVIDENCE.md`, `docs/TEST-MATRIX.md` y
`docs/AN515-58-NOTES.md`.

## Publicación del tag y la release (manual)

Ejecutar **después** de mergear la PR de cierre en `main`:

```zsh
cd ~/Desktop/DAMX/Div-Acer-Manager-Max_NitroAN515-58
GIT_SSH_COMMAND='ssh -i ~/.ssh/keyhub -o IdentitiesOnly=yes' git fetch origin --prune
git switch main
git merge --ff-only origin/main
git log --oneline -3

git tag -a v0.5.2-an515-58.1 -m "DAMX AN515-58 v0.5.2-an515-58.1"
GIT_SSH_COMMAND='ssh -i ~/.ssh/keyhub -o IdentitiesOnly=yes' git push origin v0.5.2-an515-58.1
```

Crear la release en GitHub desde el tag:

1. Abrir <https://github.com/StevenCuellar026/Div-Acer-Manager-Max_NitroAN515-58/releases/new?tag=v0.5.2-an515-58.1>.
2. Título: `DAMX AN515-58 v0.5.2-an515-58.1`.
3. Pegar el contenido de `docs/releases/v0.5.2-an515-58.1.md`.
4. Marcar **Set as the latest release** (no es prerelease).
5. Publicar la release.

Comprobar publicación:

```zsh
git ls-remote --tags origin | grep v0.5.2-an515-58.1
curl -sS https://api.github.com/repos/StevenCuellar026/Div-Acer-Manager-Max_NitroAN515-58/releases/latest |
  python3 -c 'import sys,json; r=json.load(sys.stdin); print(r.get("tag_name"), "|", r.get("name"), "|", r.get("html_url"))'
```

## Checklist de release

- [x] Documentación en español y evidencias del AN515-58.
- [x] Pruebas de hardware en `6.12.121` y `6.12.122` con Secure Boot activo.
- [x] Módulo firmado con MOK DAMX inscrita y DKMS con firma automática.
- [x] Instalador, daemon, GUI, S3 y actualización de kernel verificados.
- [x] Funciones opcionales seguras probadas y limitaciones documentadas.
- [x] Sin claves MOK ni datos sensibles en el repositorio.
- [x] Rama de cierre y notas de release preparadas.
- [ ] Tag `v0.5.2-an515-58.1` publicado en `origin` (manual, tras merge).
- [ ] Release publicada en GitHub (manual, tras merge).

## Limitaciones conocidas

- **Battery limiter:** en BIOS ≥ V2.19 el firmware acepta la orden (sysfs `0/1`)
  pero no está verificado que aplique el límite del 80 %.
- **Battery calibration:** no ejecutada por riesgo de ciclo de descarga/carga;
  los controles existen y el estado es `0` (`Not calibrating`).
- **Backlight timeout:** tras escribir, sysfs devuelve `0/1`; al arrancar puede
  devolver `-1` hasta el primer write. No se midió el apagado físico a los 30 s.
- **RGB dinámico:** modo 7 (twinkling) no implementado por el firmware del
  AN515-58; se rechaza con `-EOPNOTSUPP`.
- **Perfiles:** no existe `turbo`; opciones reales `low-power quiet balanced
  balanced-performance performance`.
- **Hibernación:** restringida por el lockdown de Secure Boot; S3 sí funciona.
- **LCD override / boot animation:** fuera del alcance de este fork.
- **NVIDIA:** los avisos de `nvidia_drm` 550 durante suspend/resume son ajenos a
  DAMX y no afectan a `linuwu_sense`.

## Licencia

GNU General Public License v3.0. Ver `LICENSE`.
