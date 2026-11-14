/**
 * Recetas e insumos de los datos de prueba: qué consume una unidad de cada
 * plato (por nombre, con los ítems de `supabase/seed.sql`) y a cuánto se
 * compra cada insumo. Nacieron con la semilla R37, cuyo generador se borró
 * con D107; hoy las usa el sembrador de B5 (`scripts/sembrar-operacion.mjs`,
 * solo local). Con esto `create_order` descuenta stock de verdad y las
 * compras alcanzan para lo que se vende. Los platos y los insumos que no
 * existan en la base se omiten sin error: el dueño puede haber cambiado la
 * carta.
 */
export type RecipeDef = readonly (readonly [ingredient: string, quantity: number])[];

const KG_BURGER_LAMB = 0.16;
const KG_BURGER_BEEF = 0.14;
const KG_BURGER_SMASH = 0.2;
const KG_BURGER_CHICKEN = 0.14;
const KG_CHEESE = 0.03;
const KG_BACON = 0.03;
const KG_SAUCE = 0.03;
const KG_LETTUCE = 0.1;
const KG_FRIES = 0.25;
const KG_CUT = 0.35;
const KG_RIBS = 0.45;
const KG_SALMON = 0.25;
const KG_PARRILLADA_MEAT = 0.3;
const KG_PICADA_MEAT = 0.15;
const KG_KIDS_MEAT = 0.1;
const KG_KIDS_CHICKEN = 0.12;
const KG_KIDS_FRIES = 0.15;
const KG_LEMON = 0.15;
const KG_LEMON_MICHELADA = 0.05;
const KG_PINEAPPLE = 0.25;
const KG_PINEAPPLE_EXTRA = 0.2;
const HALF_UNIT = 0.5;
const RUM_PER_CUBA = 0.06;
const WINE_PER_GLASS = 0.2;

const BURGER_BASE: RecipeDef = [
  ["Pan de hamburguesa", 1],
  ["Queso cheddar", KG_CHEESE],
  ["Tocino", KG_BACON],
  ["Lechuga", KG_LETTUCE],
  ["Salsa de la casa", KG_SAUCE],
];

export const DEMO_RECIPES: Record<string, RecipeDef> = {
  "Rack de Cordero": [["Rack de cordero", 1]],
  "T-Bone de Cordero": [["T-Bone de cordero", 1]],
  "Corte de Brazo y Pierna": [["Chuletas de cordero", KG_CUT]],
  "Bife de Res": [
    ["Chuletas de res", KG_CUT],
    ["Papas", KG_FRIES],
  ],
  "Costillas de Cerdo Baby Back": [
    ["Costillas cerdo baby back", KG_RIBS],
    ["Papas", KG_FRIES],
  ],
  "Filete de Pollo": [
    ["Filete de pollo", KG_CUT],
    ["Papas", KG_FRIES],
  ],
  Salmón: [["Salmón", KG_SALMON]],
  "Super Parrillada Personal": [
    ["Chuletas de res", KG_PARRILLADA_MEAT],
    ["Chorizo parrillero", 2],
    ["Papas", KG_FRIES],
    ["Gaseosa personal", 1],
  ],
  "Picada de Pollo": [
    ["Filete de pollo", KG_PICADA_MEAT],
    ["Papas", KG_FRIES],
  ],
  "Picada de Chorizo": [
    ["Chorizo cuencano", 2],
    ["Papas", KG_FRIES],
  ],
  "Picada Mixta": [
    ["Filete de pollo", KG_PICADA_MEAT],
    ["Chorizo cuencano", 2],
    ["Papas", KG_FRIES],
  ],
  "Oveja Negra": [["Carne molida de cordero", KG_BURGER_LAMB], ...BURGER_BASE],
  "Jack Daniel's Cordero": [
    ["Carne molida de cordero", KG_BURGER_LAMB],
    ["Salsa Jack Daniels", KG_SAUCE],
    ...BURGER_BASE,
  ],
  "Piña Lamb": [
    ["Carne molida de cordero", KG_BURGER_LAMB],
    ["Piña", HALF_UNIT],
    ...BURGER_BASE,
  ],
  "Big Smash": [["Carne molida de res", KG_BURGER_SMASH], ...BURGER_BASE],
  "Jack Daniel's Res": [
    ["Carne molida de res", KG_BURGER_BEEF],
    ["Salsa Jack Daniels", KG_SAUCE],
    ...BURGER_BASE,
  ],
  "Piña Grill": [
    ["Carne molida de res", KG_BURGER_BEEF],
    ["Piña", HALF_UNIT],
    ...BURGER_BASE,
  ],
  "Hamburguesa de Pollo": [
    ["Filete de pollo", KG_BURGER_CHICKEN],
    ["Salsa honey mustard", KG_SAUCE],
    ...BURGER_BASE,
  ],
  "Nuggets de Pollo (Infantil)": [
    ["Filete de pollo", KG_KIDS_CHICKEN],
    ["Papas", KG_KIDS_FRIES],
    ["Jugo del Valle", 1],
  ],
  "Hamburguesa de Res (Infantil)": [
    ["Carne molida de res", KG_KIDS_MEAT],
    ["Pan de hamburguesa", 1],
    ["Papas", KG_KIDS_FRIES],
    ["Jugo del Valle", 1],
  ],
  Huevo: [["Huevos", 1]],
  Tocino: [["Tocino", KG_BACON]],
  Queso: [["Queso cheddar", KG_CHEESE]],
  Piña: [["Piña", KG_PINEAPPLE_EXTRA]],
  "Papas fritas": [["Papas", KG_FRIES]],
  "Papas salteadas": [["Papas", KG_FRIES]],
  Aguacate: [["Aguacate", HALF_UNIT]],
  "Piña a la parrilla": [["Piña", KG_PINEAPPLE]],
  "Chorizo cuencano (3 unidades)": [["Chorizo cuencano", 3]],
  "Gaseosa personal": [["Gaseosa personal", 1]],
  "Agua sin gas": [["Agua sin gas", 1]],
  "Agua mineral": [["Agua mineral", 1]],
  "Fuze Tea": [["Fuze Tea", 1]],
  "Jugo del Valle": [["Jugo del Valle", 1]],
  Limonada: [["Limón", KG_LEMON]],
  "Club personal": [["Cerveza Club personal", 1]],
  "Club grande": [["Cerveza Club grande", 1]],
  "Pilsener grande": [["Cerveza Pilsener grande", 1]],
  Corona: [["Cerveza Corona", 1]],
  Michelada: [
    ["Cerveza Pilsener grande", 1],
    ["Limón", KG_LEMON_MICHELADA],
  ],
  "Cuba libre": [
    ["Ron", RUM_PER_CUBA],
    ["Gaseosa personal", 1],
  ],
  "Copa de vino": [["Vino Gato Negro", WINE_PER_GLASS]],
  "Botella Gato Negro": [["Vino Gato Negro", 1]],
};

/** Precio de compra por unidad del inventario (USD), para las compras semanales. */
export const INGREDIENT_PRICES: Record<string, number> = {
  "Carne molida de res": 5.9,
  "Chuletas de res": 6.8,
  "Carne molida de cordero": 7.2,
  "Chuletas de cordero": 8.5,
  "T-Bone de cordero": 6.2,
  "Rack de cordero": 7.5,
  "Filete de pollo": 3.9,
  "Costillas cerdo baby back": 5.6,
  Salmón: 11,
  "Chorizo parrillero": 0.9,
  "Chorizo cuencano": 0.65,
  Tocino: 7.5,
  "Pan de hamburguesa": 0.28,
  "Queso cheddar": 7,
  Huevos: 0.16,
  Papas: 0.85,
  Lechuga: 0.6,
  Piña: 1.4,
  Aguacate: 0.5,
  Limón: 1.3,
  "Salsa de la casa": 4.5,
  "Salsa Jack Daniels": 9.8,
  "Salsa honey mustard": 6.2,
  Ron: 11,
  "Vino Gato Negro": 7.5,
  "Cerveza Club personal": 0.95,
  "Cerveza Club grande": 1.6,
  "Cerveza Pilsener grande": 1.45,
  "Cerveza Corona": 1.35,
  "Gaseosa personal": 0.42,
  "Agua sin gas": 0.3,
  "Agua mineral": 0.42,
  "Fuze Tea": 0.55,
  "Jugo del Valle": 0.5,
};
