<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# AurviOS · A living desktop

[Español](#español) · [Website](https://aurvios.org/en/) · [Browse code](components/) · [Beta 1 source index](SOURCE-INDEX.md) · [Report a problem](https://github.com/lezerquera/AurviOS-Feedback/issues)

AurviOS began as Luis Zerquera’s personal Linux project after years of trying different distributions. Built on Arch Linux and KDE Plasma, it explores whether a desktop can notice a problem, explain what happened and let you decide what to do next.

[Why AurviOS? — a letter from the founder](https://aurvios.org/en/why-aurvios/)

**Beta 1 sources are being published in stages.** You can inspect the components below today. The [source index](SOURCE-INDEX.md) lists downloads, checksums and remaining gaps, including Proxy V10 and parts of the ISO build process. The published files alone cannot reproduce the full ISO.

## Where to start

| What would you like to inspect? | Open the code |
| --- | --- |
| How the desktop checks its own health | [Senses](components/senses-vigia-services/0.1.0-13.65/payload/usr/lib/capsule/capsule_senses.py) · [Vigía](components/senses-vigia-services/0.1.0-13.65/payload/usr/lib/capsule/capsule_vigia_health.py) |
| What Mind can do locally | [Actions](components/Mind-Backend-Native-13.65-73/payload/integration/usr/lib/capsule/actions/capsule_actions.py) · [Update workflow](components/Mind-Backend-Native-13.65-73/payload/integration/usr/lib/capsule/actions/capsule_update_workflow.py) |
| How the desktop displays activity and opens the menu | [Island](components/visual-components/plasmoids/com.leza.capsuleisland/contents/ui/main.qml) · [Orbe](components/visual-components/plasmoids/com.leza.capsuleorbecreciente/contents/ui/main.qml) |

**Does an update need an AI model?** No. Mind can read cached package information offline. Refreshing that information and downloading packages require a network connection. Installing an update requires authorization. Afterward, Mind can check installed versions separately from the installation itself.

AI tools helped build AurviOS. Connecting a language model is optional. If you choose an external provider, prompts and relevant context may reach that provider. [Review data, permissions and code paths](MIND-DATA-PERMISSIONS.md).

**Contributing.** [Tell us what happened](https://github.com/lezerquera/AurviOS-Feedback/issues/new/choose), what you expected and how to reproduce it. Remove personal details and credentials from logs before sharing. Run build tests in an isolated environment following each component’s instructions.

## Español

[Web oficial](https://aurvios.org/?lang=es) · [Explorar el código](components/) · [Fuentes de Beta 1](SOURCE-INDEX.md) · [Informar de un problema](https://github.com/lezerquera/AurviOS-Feedback/issues)

Después de años probando distribuciones de Linux, Luis Zerquera empezó AurviOS como un proyecto personal sobre Arch Linux y KDE Plasma. ¿Puede el escritorio detectar un problema, explicar qué ocurrió y dejar que tú decidas cómo actuar?

[Por qué AurviOS — carta del fundador](https://aurvios.org/por-que-aurvios/)

**Estamos publicando las fuentes de Beta 1 por etapas.** El [índice de fuentes](SOURCE-INDEX.md) reúne las descargas, las sumas de verificación y los pendientes, entre ellos Proxy V10 y parte del proceso de construcción de la ISO. Los archivos publicados aún no permiten reconstruir la ISO completa.

| ¿Qué quieres examinar? | Abrir el código |
| --- | --- |
| Cómo comprueba el escritorio su propio estado | [Senses](components/senses-vigia-services/0.1.0-13.65/payload/usr/lib/capsule/capsule_senses.py) · [Vigía](components/senses-vigia-services/0.1.0-13.65/payload/usr/lib/capsule/capsule_vigia_health.py) |
| Qué puede hacer Mind en modo local | [Acciones](components/Mind-Backend-Native-13.65-73/payload/integration/usr/lib/capsule/actions/capsule_actions.py) · [Actualizaciones](components/Mind-Backend-Native-13.65-73/payload/integration/usr/lib/capsule/actions/capsule_update_workflow.py) |
| Cómo se muestra la actividad y se abre el menú | [Island](components/visual-components/plasmoids/com.leza.capsuleisland/contents/ui/main.qml) · [Orbe](components/visual-components/plasmoids/com.leza.capsuleorbecreciente/contents/ui/main.qml) |

**¿Hace falta un modelo de IA para actualizar?** No. Mind puede consultar sin conexión la información de paquetes guardada en el equipo. Para refrescar esa información y descargar paquetes necesita red. La instalación requiere autorización. Después, Mind puede comprobar las versiones instaladas sin repetir la instalación.

Usamos herramientas de IA durante el desarrollo. Conectar un modelo de lenguaje es opcional. Si eliges un proveedor externo, puede recibir tu consulta y parte del contexto. [Consulta los datos, los permisos y las rutas del código](MIND-DATA-PERMISSIONS.md).

**Cómo participar.** [Cuéntanos qué ocurrió](https://github.com/lezerquera/AurviOS-Feedback/issues/new/choose), qué esperabas y cómo reproducirlo. Retira datos personales y credenciales de los registros antes de compartirlos. Haz las pruebas de compilación en un entorno aislado siguiendo las instrucciones de cada componente.

## Sources and licenses · Fuentes y licencias

[Configuration / Configuración](configuration/) · [Initial archive / Archivo inicial](https://github.com/lezerquera/AurviOS/raw/refs/heads/main/AurviOS-Beta1-source-initial.tar.zst) · [Pacman/libalpm](https://github.com/lezerquera/AurviOS/raw/refs/heads/main/pacman-7.1.0.r9.g54d9411-4-corresponding-source.tar.zst) · [Manifests / Manifiestos](BROWSABLE-SHA256SUMS) · [Supplement / Suplemento](FIFTH-SOURCE-SHA256SUMS)

[Initial release notes / Notas de la primera entrega](https://github.com/lezerquera/AurviOS/blob/6d2d9556bb3847e5654fe3448b00fc99112f32ae/README.md)

Licenses vary by file. See each component’s notices and license texts. The project name, artwork and official signing keys are separate. Independent builds do not imply endorsement.

Las licencias varían según el archivo. Consulta los avisos y licencias de cada componente. La marca, los recursos gráficos y las claves de firma se gestionan por separado. Una compilación independiente no implica respaldo oficial.

---
Text attribution / Atribución del texto: AurviOS project, directed by Luis Ernesto Zerquera Arcis; prepared with AI assistance, 27 December 2026. Original introductory text only: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). This statement does not relicense any other file.
