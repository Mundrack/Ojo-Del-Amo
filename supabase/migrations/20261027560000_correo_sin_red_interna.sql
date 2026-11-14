-- =====================================================================
-- F-185 · El correo propio no apunta a la propia máquina ni a una red interna
--
-- integration_input_error aceptaba cualquier servidor SMTP con forma de
-- nombre: el dueño (o quien tenga su sesión) podía usar «Probar conexión»
-- para sondear puertos de la máquina o de la red interna de la nube (B9.3,
-- parte 7). Ahora rechaza localhost, *.localhost, *.internal y las IP de
-- loopback, privadas y link-local (también la de los metadatos de la nube).
-- El nombre de la pila local (inbucket) sigue valiendo para las pruebas.
--
-- Idempotente.
-- =====================================================================

create or replace function public.integration_input_error(p_provider text, p_value text, p_config jsonb)
returns text
language plpgsql immutable
set search_path = ''
as $$
declare
  v_mode   text := coalesce(p_config->>'mode', '');
  v_sender text := coalesce(p_config->>'sender', '');
  v_host   text := coalesce(p_config->>'host', '');
  v_port   text := coalesce(p_config->>'port', '');
begin
  if p_provider = 'anthropic' then
    if coalesce(p_value, '') !~ '^sk-ant-[A-Za-z0-9_-]{20,250}$' then
      return 'La clave de la IA empieza con «sk-ant-»: cópiala completa desde la consola de Anthropic.';
    end if;
    return null;
  end if;
  -- B8.5: las claves de Google (YouTube y Gemini) no se validan por su forma
  -- (Google no la documenta y hay claves de varios tipos, B8.1): el largo y
  -- los caracteres; la Edge Function la prueba con Google antes de guardarla.
  if p_provider in ('youtube', 'google') then
    if char_length(coalesce(p_value, '')) not between 20 and 200 or p_value !~ '^[A-Za-z0-9._-]+$' then
      return case when p_provider = 'youtube'
        then 'Pega la clave de la API de YouTube completa: cópiala desde Google Cloud.'
        else 'Pega la clave de la API de Gemini completa: cópiala desde Google AI Studio.' end;
    end if;
    return null;
  end if;
  if p_provider = 'meta' then
    if coalesce(p_config->>'ig_user_id', '') !~ '^[0-9]{5,30}$' then
      return 'Escribe el ID numérico de tu cuenta de Instagram de negocio (lo da la app de Meta).';
    end if;
    -- (los cuantificadores de Postgres llegan a 255: el largo se mira aparte)
    if char_length(coalesce(p_value, '')) not between 30 and 600 or p_value !~ '^[A-Za-z0-9_-]+$' then
      return 'Pega el token de acceso de Meta completo (de larga duración).';
    end if;
    return null;
  end if;
  if p_provider = 'payphone' then
    -- 3b: el token de PayPhone Developer (largo, sin espacios) y el id de la tienda.
    if char_length(coalesce(p_value, '')) not between 40 and 2000 or p_value !~ '^[A-Za-z0-9._-]+$' then
      return 'Pega el token de PayPhone completo (PayPhone Developer → Credenciales).';
    end if;
    if coalesce(p_config->>'store_id', '') !~ '^[A-Za-z0-9-]{8,64}$' then
      return 'Escribe el id de la tienda (Store ID) que da PayPhone Developer.';
    end if;
    return null;
  end if;
  if p_provider <> 'email' then
    return 'Integración no válida.';
  end if;
  if v_sender !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' or char_length(v_sender) > 254 then
    return 'Escribe el correo desde el que salen los mensajes.';
  end if;
  if v_mode = 'resend' then
    if coalesce(p_value, '') !~ '^re_[A-Za-z0-9_-]{10,250}$' then
      return 'La clave de Resend empieza con «re_»: cópiala completa desde su panel.';
    end if;
    return null;
  end if;
  if v_mode = 'smtp' then
    if v_host !~ '^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$' or v_port !~ '^[0-9]{1,5}$'
       or v_port::int not between 1 and 65535 then
      return 'Revisa el servidor y el puerto del correo (Gmail: smtp.gmail.com, 465).';
    end if;
    -- F-185: ni la propia máquina ni una red interna (sondear puertos).
    if lower(v_host) = 'localhost' or lower(v_host) like '%.localhost' or lower(v_host) like '%.internal'
       or v_host ~ '^(0|127|10)\.' or v_host ~ '^169\.254\.' or v_host ~ '^192\.168\.'
       or v_host ~ '^172\.(1[6-9]|2[0-9]|3[01])\.' then
      return 'Ese servidor de correo no se acepta: usa el de tu proveedor (Gmail: smtp.gmail.com).';
    end if;
    if coalesce(p_value, '') !~ '^[^[:space:]]{8,128}$' then
      return 'Pega la contraseña de aplicación completa (Gmail da 16 letras).';
    end if;
    return null;
  end if;
  return 'Elige cómo sale el correo: tu correo (SMTP) o un dominio propio (Resend).';
end $$;

revoke all on function public.integration_input_error(text, text, jsonb) from public, anon, authenticated;
