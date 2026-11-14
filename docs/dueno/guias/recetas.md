# Las recetas · El Ojo del Amo

La receta de un plato dice qué insumos usa y cuánto de cada uno. Con las
recetas cargadas, cada venta descuenta el stock sola, el inventario avisa a
tiempo lo que falta y Finanzas sabe cuánto te cuesta cada plato. Sin receta,
un plato se vende pero no descuenta nada (B10.2 del plan de cierre).

## 1. Dos caminos

- **A mano, en el panel:** Inventario → «Objetivos y recetas», plato por
  plato. Sirve para pocos platos o para corregir uno.
- **Con un archivo, para todos de una vez** (son 59 platos): llenas una hoja
  de cálculo y se importa con un comando. Es lo que respondiste en la
  pregunta Q-B10.3 del plan.

## 2. El archivo

Es una tabla con cuatro columnas. Puedes hacerla en Excel o en Google
Sheets y guardarla como CSV:

| plato | insumo | cantidad | objetivo |
| --- | --- | --- | --- |
| Piña Lamb | Pan brioche | 1 | 12 |
| Piña Lamb | Carne de cordero | 0,18 | 12 |
| Piña Lamb | Piña | 0,05 | 12 |
| Limonada | Limón | 0,05 | 20 |

- **plato:** como se llama en la carta. Las mayúsculas y las tildes no
  importan («piña lamb» vale).
- **insumo:** como se llama en el Inventario. Si un insumo no existe, créalo
  primero en Inventario → «Nuevo insumo».
- **cantidad:** cuánto lleva **una porción**, en la unidad del insumo (si el
  cordero se cuenta en kg, 180 g son 0,18). Se puede escribir con coma o con
  punto.
- **objetivo** (opcional): cuántas porciones quieres poder preparar; con él
  el inventario calcula el mínimo de cada insumo. Va el mismo número en
  todas las líneas del plato. Si lo dejas vacío, el plato se queda con el que
  ya tenía.
- **variante** (opcional): si una variante lleva otra receta, por ejemplo la
  «Doble» con dos carnes, sus líneas llevan aquí su nombre (Doble, Triple…).
  Una variante sin líneas propias usa la receta del plato, como decidiste el
  25-oct.
- **combo** (opcional): «sí» en las líneas de lo que agrega el combo (las
  papas, la gaseosa). Se descuenta además de la receta cuando piden el combo.
  Es una sola para el plato, sin variante.

| plato | insumo | cantidad | objetivo | variante | combo |
| --- | --- | --- | --- | --- | --- |
| Big Smash | Carne smash | 1 | 15 | | |
| Big Smash | Pan brioche | 1 | 15 | | |
| Big Smash | Carne smash | 3 | 15 | Triple | |
| Big Smash | Pan brioche | 1 | 15 | Triple | |
| Big Smash | Papas | 0,2 | 15 | | sí |
| Big Smash | Gaseosa | 1 | 15 | | sí |

En el ejemplo, la «Triple» descuenta 3 carnes y 1 pan; la «Normal», la
receta del plato; y el combo, además, sus papas y su gaseosa.

Una línea por insumo. Para no empezar de cero, te puedo sacar el archivo con
las recetas que hay hoy y los platos que faltan, ya en el orden de la carta.

## 3. Lo que tienes que saber

- **Cada plato del archivo queda con su receta completa:** lo que no esté en
  el archivo se le quita a ese plato. Un plato que no está en el archivo no
  se toca.
- Un insumo va una sola vez en cada receta (puede estar en la del plato, en
  la de una variante y en la del combo).
- **Primero se revisa sin guardar nada:** el importador dice qué guardaría,
  plato por plato, y qué líneas hay que corregir (un nombre que no existe,
  con el parecido que sí existe; una cantidad que no sirve; un insumo
  repetido). Si hay una sola línea mala, no guarda nada.
- Después se guarda, plato por plato, con tu cuenta (la base revisa todo de
  nuevo) y al final dice cuántos platos activos siguen sin receta.

## 4. Antes de encender el control de stock

1. **Cuenta lo que hay** y ponlo en Inventario: toca la cantidad de cada
   insumo y guárdala como «Ajuste».
2. **Carga las recetas** (este archivo).
3. **Los extras con precio de las hamburguesas** (por ejemplo, el huevo o la
   piña) van en el editor del plato, en «Ingredientes personalizables».

## 5. Para el técnico

```
npm run recetas:importar -- --exportar recetas.csv   # las recetas de hoy
npm run recetas:importar -- recetas.csv              # revisa (no guarda)
npm run recetas:importar -- recetas.csv --aplicar    # guarda
```

Entra con la cuenta del dueño y el código de su app autenticadora; usa
`set_recipe`, nunca la clave `service_role`. Escribe en la base a la que
apunta `.env.local`: si no es la local, `--aplicar` pide además
`--allow-remote` (regla B13), y en producción, solo con el permiso del
dueño. El código:
`scripts/importar-recetas.mjs` y `lib/recipes-import-pure.ts`, con sus
pruebas en `tests/unit/recetas-importar.test.ts`.
