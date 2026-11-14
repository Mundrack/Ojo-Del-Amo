-- =====================================================================
--  seed.sql · Datos iniciales de El Ojo del Amo
--
--  Se ejecuta DESPUÉS de las migraciones (supabase db reset lo hace solo).
--  Idempotente: cada bloque usa ON CONFLICT, así que puede correrse varias
--  veces sin duplicar nada. NO borra datos existentes.
--
--  Contiene únicamente datos de catálogo (categorías, carta, inventario
--  base). Nunca contiene usuarios, pedidos ni credenciales.
-- =====================================================================

-- 1) Categorías de la carta (tabla normalizada; antes era texto libre)
insert into public.menu_categories (key, label, sort_order) values
  ('especialidades','Especialidades de la Casa',10),
  ('tradicion','Tradición Ecuatoriana',20),
  ('parrilla','Parrilla',30),
  ('entradas','Entradas',40),
  ('hamburguesas_cordero','Hamburguesas de Cordero',50),
  ('hamburguesas_res','Hamburguesas de Res',60),
  ('hamburguesas_pollo','Hamburguesas de Pollo',70),
  ('menu_infantil','Menú Infantil',80),
  ('extras','Extras para hamburguesas',90),
  ('porciones','Porciones',100),
  ('bebidas','Bebidas',110),
  ('cocteles','Cócteles y Vinos',120),
  ('cervezas','Cervezas',130),
  ('micheladas','Micheladas',140)
on conflict (key) do update set label = excluded.label, sort_order = excluded.sort_order;

-- 1a) «Agrégale» (6.1): Extras y Porciones se ofrecen dentro de cada plato.
--     La migración 20261017010000 las enciende en una base que ya tenía la
--     carta; en una base nueva corre antes que esta semilla y no encontraba
--     ninguna categoría (F-229).
update public.menu_categories set is_addon = true
 where key in ('extras', 'porciones') and not is_addon;

-- 1b) Traducciones de las categorías (docs/20). La web usa hoy los nombres de
--     messages/*.json porque la lista de categorías es fija en el código; la
--     columna deja el dato listo para cuando las categorías sean dinámicas.
update public.menu_categories as c
   set translations = c.translations || jsonb_build_object(
         'en', jsonb_build_object('name', v.name_en))
  from (values
    ('especialidades',       'House Specialties'),
    ('tradicion',            'Ecuadorian Tradition'),
    ('parrilla',             'Grill'),
    ('entradas',             'Starters'),
    ('hamburguesas_cordero', 'Lamb Burgers'),
    ('hamburguesas_res',     'Beef Burgers'),
    ('hamburguesas_pollo',   'Chicken Burgers'),
    ('menu_infantil',        'Kids Menu'),
    ('extras',               'Burger Extras'),
    ('porciones',            'Sides'),
    ('bebidas',              'Drinks'),
    ('cocteles',             'Cocktails & Wine'),
    ('cervezas',             'Beers'),
    ('micheladas',           'Micheladas')
  ) as v(key, name_en)
 where c.key = v.key;

-- 2) Inventario base (cantidad 0: el dueño carga el stock real)
insert into public.inventory_items (name, unit, quantity, min_quantity, category)
values
  -- Proteínas
  ('Carne molida de res','kg',0,null,'proteinas'),
  ('Chuletas de res','kg',0,null,'proteinas'),
  ('Carne molida de cordero','kg',0,null,'proteinas'),
  ('Chuletas de cordero','kg',0,null,'proteinas'),
  ('T-Bone de cordero','unidad',0,null,'proteinas'),
  ('Rack de cordero','unidad',0,null,'proteinas'),
  ('Filete de pollo','kg',0,null,'proteinas'),
  ('Costillas cerdo baby back','kg',0,null,'proteinas'),
  ('Salmón','kg',0,null,'proteinas'),
  ('Chorizo parrillero','unidad',0,null,'proteinas'),
  ('Chorizo cuencano','unidad',0,null,'proteinas'),
  ('Tocino','kg',0,null,'proteinas'),
  -- Panadería
  ('Pan de hamburguesa','unidad',0,null,'panaderia'),
  -- Lácteos
  ('Queso cheddar','kg',0,null,'lacteos'),
  ('Queso provolone ahumado','kg',0,null,'lacteos'),
  ('Huevos','unidad',0,null,'lacteos'),
  -- Verduras y frutas
  ('Papas','kg',0,null,'verduras'),
  ('Lechuga','unidad',0,null,'verduras'),
  ('Cebolla','kg',0,null,'verduras'),
  ('Cebolla caramelizada','kg',0,null,'verduras'),
  ('Zuquini verde','kg',0,null,'verduras'),
  ('Zuquini amarillo','kg',0,null,'verduras'),
  ('Piña','unidad',0,null,'frutas'),
  ('Aguacate','unidad',0,null,'frutas'),
  ('Limón','kg',0,null,'frutas'),
  -- Salsas
  ('Salsa BBQ','litro',0,null,'salsas'),
  ('Salsa Jack Daniels','litro',0,null,'salsas'),
  ('Salsa honey mustard','litro',0,null,'salsas'),
  ('Salsa de la casa','litro',0,null,'salsas'),
  -- Licores
  ('Jack Daniels','botella',0,null,'licores'),
  ('Ron','botella',0,null,'licores'),
  ('Vino Gato Negro','botella',0,null,'licores'),
  -- Cervezas
  ('Cerveza Club personal','unidad',0,null,'cervezas'),
  ('Cerveza Club grande','unidad',0,null,'cervezas'),
  ('Cerveza Pilsener grande','unidad',0,null,'cervezas'),
  ('Cerveza Corona','unidad',0,null,'cervezas'),
  -- Bebidas
  ('Gaseosa personal','unidad',0,null,'bebidas'),
  ('Agua sin gas','unidad',0,null,'bebidas'),
  ('Agua mineral','unidad',0,null,'bebidas'),
  ('Fuze Tea','unidad',0,null,'bebidas'),
  ('Jugo del Valle','unidad',0,null,'bebidas')
on conflict (name) do nothing;

-- 3) Carta completa (59 platos). image_url queda null hasta subir fotos.
insert into public.menu_items
  (name, category, price, description, variants, combo_extra_price, combo_description, weight_grams, availability_note, is_active, sort_order)
values
-- Especialidades
('Rack de Cordero','especialidades',16.5,'Corte tipo francés con cinco piezas individuales con hueso, asado para resaltar la suavidad y sabor natural del cordero.',null,null,null,null,null,true,1),
('T-Bone de Cordero','especialidades',14,'Corte especial a la parrilla que combina jugosidad y sabor intenso.',null,null,null,350,null,true,2),
('Corte de Brazo y Pierna','especialidades',10.5,'Corte tradicional de cordero, jugoso y lleno de sabor.',null,null,null,350,null,true,3),
-- Tradición
('Seco de Chivo','tradicion',8.5,'Plato tradicional ecuatoriano.',null,null,null,null,null,true,10),
('Yaguarlocro','tradicion',6.5,'Sopa tradicional ecuatoriana.',null,null,null,null,'Solo sábados y domingos',true,11),
-- Parrilla
('Bife de Res','parrilla',11,'A la parrilla, acompañado de vegetales salteados y papas cocidas a las finas hierbas.',null,null,null,350,null,true,20),
('Costillas de Cerdo Baby Back','parrilla',11.5,'Costillas jugosas con acompañantes de la casa.',null,null,null,450,null,true,21),
('Filete de Pollo','parrilla',8,'Pollo a la parrilla con acompañantes.',null,null,null,350,null,true,22),
('Salmón','parrilla',15.5,'Salmón fresco con acompañantes.',null,null,null,250,null,true,23),
('Super Parrillada Personal','parrilla',14.5,'550g de proteína, 2 chorizos parrilleros, mix de vegetales, papas fritas y gaseosa.',null,null,null,550,null,true,24),
-- Entradas
('Picada de Pollo','entradas',5.25,'Pollo, papas fritas y salsa de la casa.',null,null,null,null,null,true,30),
('Picada de Chorizo','entradas',5.25,'Chorizo, papas fritas y salsa de la casa.',null,null,null,null,null,true,31),
('Picada Mixta','entradas',7.25,'Pollo, chorizo, papas fritas y salsa de la casa.',null,null,null,null,null,true,32),
-- Hamburguesas cordero
('Oveja Negra','hamburguesas_cordero',null,'160g de carne premium de cordero, queso cheddar, tocino, cebolla caramelizada, salsa de la casa y lechuga fresca.','[{"key":"normal","label":"Normal","price":5.5},{"key":"doble","label":"Doble","price":7},{"key":"triple","label":"Triple","price":8.5}]'::jsonb,2,'con papas y gaseosa',160,null,true,40),
('Jack Daniel''s Cordero','hamburguesas_cordero',null,'160g de carne premium de cordero, salsa Jack Daniel''s, queso provolone ahumado, tocino, salsa de la casa y lechuga fresca.','[{"key":"normal","label":"Normal","price":6.25},{"key":"doble","label":"Doble","price":7.75},{"key":"triple","label":"Triple","price":9.25}]'::jsonb,2,'con papas y gaseosa',160,null,true,41),
('Piña Lamb','hamburguesas_cordero',null,'160g de carne premium de cordero, piña a la parrilla, queso provolone ahumado, tocino, salsa de la casa, salsa BBQ y lechuga fresca.','[{"key":"normal","label":"Normal","price":6.25},{"key":"doble","label":"Doble","price":7.75},{"key":"triple","label":"Triple","price":9.25}]'::jsonb,2,'con papas y gaseosa',160,null,true,42),
-- Hamburguesas res
('Big Smash','hamburguesas_res',null,'200g de carne premium de res, doble queso cheddar, doble tocino, cebolla caramelizada, salsa de la casa y lechuga fresca.','[{"key":"normal","label":"Normal","price":6},{"key":"triple","label":"Triple","price":9}]'::jsonb,2,'con papas y gaseosa',200,null,true,50),
('Jack Daniel''s Res','hamburguesas_res',null,'140g de carne premium de res, salsa Jack Daniel''s, queso provolone ahumado, tocino, salsa de la casa y lechuga fresca.','[{"key":"normal","label":"Normal","price":5.25},{"key":"doble","label":"Doble","price":6.75},{"key":"triple","label":"Triple","price":8.25}]'::jsonb,2,'con papas y gaseosa',140,null,true,51),
('Piña Grill','hamburguesas_res',null,'140g de carne premium de res, piña a la parrilla, queso provolone ahumado, tocino, salsa de la casa, salsa BBQ y lechuga fresca.','[{"key":"normal","label":"Normal","price":5.25},{"key":"doble","label":"Doble","price":6.75},{"key":"triple","label":"Triple","price":8.25}]'::jsonb,2,'con papas y gaseosa',140,null,true,52),
-- Hamburguesa pollo
('Hamburguesa de Pollo','hamburguesas_pollo',null,'140g de pollo, tocino ahumado, doble queso cheddar, salsa honey mustard y lechuga fresca.','[{"key":"normal","label":"Normal","price":5.75},{"key":"doble","label":"Doble","price":7.25},{"key":"triple","label":"Triple","price":8.75}]'::jsonb,2,'con papas y gaseosa',140,null,true,60),
-- Menú infantil
('Nuggets de Pollo (Infantil)','menu_infantil',6,'Incluye papas fritas, Jugo del Valle y una sorpresa.',null,null,null,null,null,true,70),
('Hamburguesa de Res (Infantil)','menu_infantil',6,'Incluye papas fritas, Jugo del Valle y una sorpresa.',null,null,null,null,null,true,71),
-- Extras
('Huevo','extras',1,null,null,null,null,null,null,true,80),
('Tocino','extras',0.9,null,null,null,null,null,null,true,81),
('Queso','extras',0.8,null,null,null,null,null,null,true,82),
('Piña','extras',1.5,null,null,null,null,null,null,true,83),
-- Porciones
('Papas fritas','porciones',2.25,null,null,null,null,null,null,true,90),
('Papas salteadas','porciones',2.25,null,null,null,null,null,null,true,91),
('Arroz','porciones',2,null,null,null,null,null,null,true,92),
('Vegetales salteados','porciones',2,null,null,null,null,null,null,true,93),
('Ensalada fresca','porciones',2.5,null,null,null,null,null,null,true,94),
('Aguacate','porciones',1,null,null,null,null,null,null,true,95),
('Piña a la parrilla','porciones',1.5,null,null,null,null,null,null,true,96),
('Porción de seco de chivo','porciones',6.75,null,null,null,null,null,null,true,97),
('Chorizo cuencano (3 unidades)','porciones',2.25,null,null,null,null,null,null,true,98),
-- Bebidas
('Gaseosa personal','bebidas',1,null,null,null,null,null,null,true,100),
('Agua sin gas','bebidas',1.15,null,null,null,null,null,null,true,101),
('Agua mineral','bebidas',1.3,null,null,null,null,null,null,true,102),
('Fuze Tea','bebidas',1.3,null,null,null,null,null,null,true,103),
('Jugo del Valle','bebidas',1.25,null,null,null,null,null,null,true,104),
('Té helado','bebidas',2.75,null,null,null,null,null,null,true,105),
('Limonada','bebidas',2,null,null,null,null,null,null,true,106),
('Jugo natural','bebidas',2,null,null,null,null,null,null,true,107),
('Jarra de jugo natural','bebidas',4.5,null,null,null,null,null,null,true,108),
('Café americano','bebidas',1.5,null,null,null,null,null,null,true,109),
('Té caliente','bebidas',1.5,null,null,null,null,null,null,true,110),
-- Cócteles
('Botella Gato Negro','cocteles',19,null,null,null,null,null,null,true,120),
('Copa de vino','cocteles',6,null,null,null,null,null,null,true,121),
('Mojito frutos rojos','cocteles',4.5,null,null,null,null,null,null,true,122),
('Mojito maracuyá','cocteles',4.5,null,null,null,null,null,null,true,123),
('Mojito limón','cocteles',4.5,null,null,null,null,null,null,true,124),
('Cuba libre','cocteles',4.5,null,null,null,null,null,null,true,125),
('Promoción 3 cócteles','cocteles',12,null,null,null,null,null,null,true,126),
-- Cervezas
('Club personal','cervezas',2.5,null,null,null,null,null,null,true,130),
('Club grande','cervezas',3.75,null,null,null,null,null,null,true,131),
('Pilsener grande','cervezas',3.5,null,null,null,null,null,null,true,132),
('Corona','cervezas',2.75,null,null,null,null,null,null,true,133),
-- Micheladas
('Michelada','micheladas',3.5,null,null,null,null,null,null,true,140),
('Promoción 3 micheladas','micheladas',10,null,null,null,null,null,null,true,141)
on conflict (category, name) do nothing;

-- 4) Bebidas alcohólicas: requieren aviso de mayoría de edad en la web
update public.menu_items set is_alcohol = true
where category in ('cocteles','cervezas','micheladas') and is_alcohol = false;
