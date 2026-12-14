---
paths:
  - "**/src/**/*.php"
---

# Diseño de clases — señales para revisar

**Alcance:** carga bajo demanda al tocar `src/**/*.php`. Complementa `symfony.md` (controladores delgados, voters, repositorios por intención); no lo repite. Los números son heurísticas de partida, no reglas duras: una señal pide mirar la clase, no refactorizarla.

- **SRP:** más de ~8 dependencias en el constructor, más de ~15 métodos públicos o ~500 líneas suele indicar que la clase hace más de una cosa — descríbela en una frase; si lleva "y", divídela.
- **DIP:** interfaz solo en las fronteras que cambian o se doblan en tests (HTTP externo, correo, reloj, almacenamiento); no una interfaz por clase.
- **Composición antes que herencia:** hereda solo para especializar un tipo real (`AbstractReport`); para reutilizar código, inyecta un colaborador.
- **Ley de Deméter:** evita `$a->getB()->getC()->hacer()`; pídele el resultado a `$a`.
- **Obsesión por primitivos:** un `string`/`int` con reglas propias (email, monto, estado) merece un value object o enum (ver `ub-mode-php`, "Model the Domain").
- **Parámetros booleanos que cambian el comportamiento** (`export($data, true)`): separa en dos métodos o usa un enum con nombre.
- **Envidia de funcionalidad:** un método que usa más datos de otra clase que de la suya pertenece a esa otra.
- **Cirugía a escopetazos:** si un cambio pequeño obliga a editar muchas clases, falta una abstracción en un solo lugar.

**En código legacy:** una señal vieja no es motivo para ampliar el ticket. Anótala y, si vale la pena, resuélvela en un commit aparte, con tests de caracterización primero (`ub-mode-php`, "Refactoring").
