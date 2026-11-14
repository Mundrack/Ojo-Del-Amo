-- =====================================================================
-- F-185 · El correo propio no apunta a la propia máquina ni a una red
-- interna (migración 20261027560000, docs/02) · pruebas como postgres (CI).
--
-- integration_input_error rechaza un servidor SMTP que es localhost, un
-- *.internal o una IP de loopback, privada o link-local; acepta el de un
-- proveedor y el de la pila local (inbucket).
-- =====================================================================
\set ON_ERROR_STOP on

do $$
declare
  v_bad  text[] := array['localhost', 'correo.localhost', 'metadata.google.internal', '127.0.0.1',
                         '10.0.0.5', '172.16.0.9', '172.31.255.1', '192.168.1.10', '169.254.169.254', '0.0.0.0'];
  v_good text[] := array['smtp.gmail.com', 'inbucket', '172.32.0.1', 'mail.example.com'];
  v_h    text;
  v_err  text;
begin
  foreach v_h in array v_bad loop
    v_err := public.integration_input_error('email', 'clave-de-prueba-123',
               jsonb_build_object('mode', 'smtp', 'sender', 'prueba@example.com', 'host', v_h, 'port', '465'));
    if v_err is null then
      raise exception 'FALLA: el servidor % debía rechazarse', v_h;
    end if;
  end loop;
  foreach v_h in array v_good loop
    v_err := public.integration_input_error('email', 'clave-de-prueba-123',
               jsonb_build_object('mode', 'smtp', 'sender', 'prueba@example.com', 'host', v_h, 'port', '465'));
    if v_err is not null then
      raise exception 'FALLA: el servidor % debía aceptarse: %', v_h, v_err;
    end if;
  end loop;
  raise notice 'OK: se rechazan la propia máquina y las redes internas; un proveedor y la pila local, no';
end $$;
