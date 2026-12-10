export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.18"
  }
  public: {
    Tables: {
      bitacora: {
        Row: {
          accion: string
          calificacion_id: number | null
          corredor_id: number | null
          fecha_hora: string
          id: number
          origen: Database["public"]["Enums"]["origen_calif"] | null
          usuario_id: string | null
          valor_anterior: Json | null
          valor_nuevo: Json | null
        }
        ComputedFields: never
        Insert: {
          accion: string
          calificacion_id?: number | null
          corredor_id?: number | null
          fecha_hora?: string
          id?: never
          origen?: Database["public"]["Enums"]["origen_calif"] | null
          usuario_id?: string | null
          valor_anterior?: Json | null
          valor_nuevo?: Json | null
        }
        Update: {
          accion?: string
          calificacion_id?: number | null
          corredor_id?: number | null
          fecha_hora?: string
          id?: never
          origen?: Database["public"]["Enums"]["origen_calif"] | null
          usuario_id?: string | null
          valor_anterior?: Json | null
          valor_nuevo?: Json | null
        }
        Relationships: [
          {
            foreignKeyName: "bitacora_corredor_id_fkey"
            columns: ["corredor_id"]
            isOneToOne: false
            referencedRelation: "corredores"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "bitacora_usuario_id_fkey"
            columns: ["usuario_id"]
            isOneToOne: false
            referencedRelation: "usuarios"
            referencedColumns: ["id"]
          },
        ]
      }
      calificaciones: {
        Row: {
          calificacion_oficial_id: number | null
          carga_id: number | null
          corredor_id: number | null
          creado_en: string
          creado_por: string
          descripcion: string
          ejercicio: number
          factor_actualizacion: number
          fecha_pago: string
          id: number
          instrumento: string
          isfut: boolean
          mercado: string
          modificado_en: string | null
          origen: Database["public"]["Enums"]["origen_calif"]
          secuencia_evento: number
        }
        ComputedFields: never
        Insert: {
          calificacion_oficial_id?: number | null
          carga_id?: number | null
          corredor_id?: number | null
          creado_en?: string
          creado_por: string
          descripcion: string
          ejercicio: number
          factor_actualizacion?: number
          fecha_pago: string
          id?: never
          instrumento: string
          isfut?: boolean
          mercado: string
          modificado_en?: string | null
          origen: Database["public"]["Enums"]["origen_calif"]
          secuencia_evento: number
        }
        Update: {
          calificacion_oficial_id?: number | null
          carga_id?: number | null
          corredor_id?: number | null
          creado_en?: string
          creado_por?: string
          descripcion?: string
          ejercicio?: number
          factor_actualizacion?: number
          fecha_pago?: string
          id?: never
          instrumento?: string
          isfut?: boolean
          mercado?: string
          modificado_en?: string | null
          origen?: Database["public"]["Enums"]["origen_calif"]
          secuencia_evento?: number
        }
        Relationships: [
          {
            foreignKeyName: "calificaciones_calificacion_oficial_id_fkey"
            columns: ["calificacion_oficial_id"]
            isOneToOne: false
            referencedRelation: "calificaciones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_calificacion_oficial_id_fkey"
            columns: ["calificacion_oficial_id"]
            isOneToOne: false
            referencedRelation: "v_calificaciones_vigentes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_calificacion_oficial_id_fkey"
            columns: ["calificacion_oficial_id"]
            isOneToOne: false
            referencedRelation: "v_grilla_calificaciones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_carga_id_fkey"
            columns: ["carga_id"]
            isOneToOne: false
            referencedRelation: "cargas_masivas"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_corredor_id_fkey"
            columns: ["corredor_id"]
            isOneToOne: false
            referencedRelation: "corredores"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_creado_por_fkey"
            columns: ["creado_por"]
            isOneToOne: false
            referencedRelation: "usuarios"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_instrumento_fkey"
            columns: ["instrumento"]
            isOneToOne: false
            referencedRelation: "instrumentos"
            referencedColumns: ["nemo"]
          },
          {
            foreignKeyName: "calificaciones_mercado_fkey"
            columns: ["mercado"]
            isOneToOne: false
            referencedRelation: "mercados"
            referencedColumns: ["codigo"]
          },
        ]
      }
      carga_preparacion: {
        Row: {
          carga_id: string
          corredor_id: number
          creado_en: string
          descripcion: string | null
          ejercicio: string | null
          errores: Json | null
          fec_pago: string | null
          fila: number
          mercado: string | null
          montos: NonNullable<Json>
          nemo: string | null
          posicion: number
          sec_eve: string | null
          usuario_id: string
        }
        ComputedFields: never
        Insert: {
          carga_id: string
          corredor_id?: number
          creado_en?: string
          descripcion?: string | null
          ejercicio?: string | null
          errores?: Json | null
          fec_pago?: string | null
          fila: number
          mercado?: string | null
          montos: NonNullable<Json>
          nemo?: string | null
          posicion: number
          sec_eve?: string | null
          usuario_id?: string
        }
        Update: {
          carga_id?: string
          corredor_id?: number
          creado_en?: string
          descripcion?: string | null
          ejercicio?: string | null
          errores?: Json | null
          fec_pago?: string | null
          fila?: number
          mercado?: string | null
          montos?: NonNullable<Json>
          nemo?: string | null
          posicion?: number
          sec_eve?: string | null
          usuario_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "carga_preparacion_corredor_id_fkey"
            columns: ["corredor_id"]
            isOneToOne: false
            referencedRelation: "corredores"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "carga_preparacion_usuario_id_fkey"
            columns: ["usuario_id"]
            isOneToOne: false
            referencedRelation: "usuarios"
            referencedColumns: ["id"]
          },
        ]
      }
      cargas_masivas: {
        Row: {
          corredor_id: number | null
          creado_en: string
          estado: string
          filas_error: number
          filas_total: number
          id: number
          nombre_archivo: string
          ruta_storage: string
          tipo: string
          usuario_id: string
        }
        ComputedFields: never
        Insert: {
          corredor_id?: number | null
          creado_en?: string
          estado: string
          filas_error?: number
          filas_total: number
          id?: never
          nombre_archivo: string
          ruta_storage: string
          tipo: string
          usuario_id: string
        }
        Update: {
          corredor_id?: number | null
          creado_en?: string
          estado?: string
          filas_error?: number
          filas_total?: number
          id?: never
          nombre_archivo?: string
          ruta_storage?: string
          tipo?: string
          usuario_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "cargas_masivas_corredor_id_fkey"
            columns: ["corredor_id"]
            isOneToOne: false
            referencedRelation: "corredores"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "cargas_masivas_usuario_id_fkey"
            columns: ["usuario_id"]
            isOneToOne: false
            referencedRelation: "usuarios"
            referencedColumns: ["id"]
          },
        ]
      }
      columnas_sii: {
        Row: {
          en_suma_validacion: boolean
          nombre_oficial: string
          numero: number
          tipo: string
        }
        ComputedFields: never
        Insert: {
          en_suma_validacion?: boolean
          nombre_oficial: string
          numero: number
          tipo: string
        }
        Update: {
          en_suma_validacion?: boolean
          nombre_oficial?: string
          numero?: number
          tipo?: string
        }
        Relationships: []
      }
      corredores: {
        Row: {
          activo: boolean
          id: number
          razon_social: string
          rut: string
        }
        ComputedFields: never
        Insert: {
          activo?: boolean
          id?: number
          razon_social: string
          rut: string
        }
        Update: {
          activo?: boolean
          id?: number
          razon_social?: string
          rut?: string
        }
        Relationships: []
      }
      factores: {
        Row: {
          calificacion_id: number
          columna: number
          factor: number
          monto: number | null
        }
        ComputedFields: never
        Insert: {
          calificacion_id: number
          columna: number
          factor: number
          monto?: number | null
        }
        Update: {
          calificacion_id?: number
          columna?: number
          factor?: number
          monto?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "factores_calificacion_id_fkey"
            columns: ["calificacion_id"]
            isOneToOne: false
            referencedRelation: "calificaciones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "factores_calificacion_id_fkey"
            columns: ["calificacion_id"]
            isOneToOne: false
            referencedRelation: "v_calificaciones_vigentes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "factores_calificacion_id_fkey"
            columns: ["calificacion_id"]
            isOneToOne: false
            referencedRelation: "v_grilla_calificaciones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "factores_columna_fkey"
            columns: ["columna"]
            isOneToOne: false
            referencedRelation: "columnas_sii"
            referencedColumns: ["numero"]
          },
        ]
      }
      instrumentos: {
        Row: {
          inscrito: boolean
          mercado: string
          nemo: string
          nombre: string | null
        }
        ComputedFields: never
        Insert: {
          inscrito?: boolean
          mercado: string
          nemo: string
          nombre?: string | null
        }
        Update: {
          inscrito?: boolean
          mercado?: string
          nemo?: string
          nombre?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "instrumentos_mercado_fkey"
            columns: ["mercado"]
            isOneToOne: false
            referencedRelation: "mercados"
            referencedColumns: ["codigo"]
          },
        ]
      }
      mercados: {
        Row: {
          calculo_automatico: boolean
          codigo: string
          declaracion: string
          nombre: string
        }
        ComputedFields: never
        Insert: {
          calculo_automatico?: boolean
          codigo: string
          declaracion: string
          nombre: string
        }
        Update: {
          calculo_automatico?: boolean
          codigo?: string
          declaracion?: string
          nombre?: string
        }
        Relationships: []
      }
      sesiones_actividad: {
        Row: {
          creada_en: string
          navegador: string | null
          session_id: string
          ultima_actividad: string
          usuario_id: string
        }
        ComputedFields: never
        Insert: {
          creada_en?: string
          navegador?: string | null
          session_id: string
          ultima_actividad?: string
          usuario_id: string
        }
        Update: {
          creada_en?: string
          navegador?: string | null
          session_id?: string
          ultima_actividad?: string
          usuario_id?: string
        }
        Relationships: []
      }
      usuarios: {
        Row: {
          activo: boolean
          consentimiento_en: string | null
          corredor_id: number | null
          correo: string
          creado_en: string
          creado_por: string | null
          desactivado_en: string | null
          desactivado_por: string | null
          id: string
          nombre: string
          rol: Database["public"]["Enums"]["rol_usuario"]
          rut: string
        }
        ComputedFields: never
        Insert: {
          activo?: boolean
          consentimiento_en?: string | null
          corredor_id?: number | null
          correo: string
          creado_en?: string
          creado_por?: string | null
          desactivado_en?: string | null
          desactivado_por?: string | null
          id: string
          nombre: string
          rol: Database["public"]["Enums"]["rol_usuario"]
          rut: string
        }
        Update: {
          activo?: boolean
          consentimiento_en?: string | null
          corredor_id?: number | null
          correo?: string
          creado_en?: string
          creado_por?: string | null
          desactivado_en?: string | null
          desactivado_por?: string | null
          id?: string
          nombre?: string
          rol?: Database["public"]["Enums"]["rol_usuario"]
          rut?: string
        }
        Relationships: [
          {
            foreignKeyName: "usuarios_corredor_id_fkey"
            columns: ["corredor_id"]
            isOneToOne: false
            referencedRelation: "corredores"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "usuarios_creado_por_fkey"
            columns: ["creado_por"]
            isOneToOne: false
            referencedRelation: "usuarios"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "usuarios_desactivado_por_fkey"
            columns: ["desactivado_por"]
            isOneToOne: false
            referencedRelation: "usuarios"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Views: {
      v_bitacora: {
        Row: {
          accion: string | null
          calificacion_id: number | null
          corredor_id: number | null
          corredor_nombre: string | null
          ejercicio: number | null
          fecha_hora: string | null
          id: number | null
          instrumento: string | null
          mercado: string | null
          origen: Database["public"]["Enums"]["origen_calif"] | null
          secuencia_evento: number | null
          usuario_id: string | null
          usuario_nombre: string | null
          valor_anterior: Json | null
          valor_nuevo: Json | null
        }
        ComputedFields: never
        Insert: {
          accion?: string | null
          calificacion_id?: number | null
          corredor_id?: number | null
          corredor_nombre?: never
          ejercicio?: never
          fecha_hora?: string | null
          id?: number | null
          instrumento?: never
          mercado?: never
          origen?: Database["public"]["Enums"]["origen_calif"] | null
          secuencia_evento?: never
          usuario_id?: string | null
          usuario_nombre?: never
          valor_anterior?: never
          valor_nuevo?: never
        }
        Update: {
          accion?: string | null
          calificacion_id?: number | null
          corredor_id?: number | null
          corredor_nombre?: never
          ejercicio?: never
          fecha_hora?: string | null
          id?: number | null
          instrumento?: never
          mercado?: never
          origen?: Database["public"]["Enums"]["origen_calif"] | null
          secuencia_evento?: never
          usuario_id?: string | null
          usuario_nombre?: never
          valor_anterior?: never
          valor_nuevo?: never
        }
        Relationships: [
          {
            foreignKeyName: "bitacora_corredor_id_fkey"
            columns: ["corredor_id"]
            isOneToOne: false
            referencedRelation: "corredores"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "bitacora_usuario_id_fkey"
            columns: ["usuario_id"]
            isOneToOne: false
            referencedRelation: "usuarios"
            referencedColumns: ["id"]
          },
        ]
      }
      v_calificaciones_vigentes: {
        Row: {
          calificacion_oficial_id: number | null
          corredor_id: number | null
          descripcion: string | null
          ejercicio: number | null
          es_ajuste_local: boolean | null
          f08: number | null
          f09: number | null
          f10: number | null
          f11: number | null
          f12: number | null
          f13: number | null
          f14: number | null
          f15: number | null
          f16: number | null
          f17: number | null
          f18: number | null
          f19: number | null
          f20: number | null
          f21: number | null
          f22: number | null
          f23: number | null
          f24: number | null
          f25: number | null
          f26: number | null
          f27: number | null
          f28: number | null
          f29: number | null
          f30: number | null
          f31: number | null
          f32: number | null
          f33: number | null
          f34: number | null
          f35: number | null
          f36: number | null
          f37: number | null
          factor_actualizacion: number | null
          fecha_pago: string | null
          fecha_pago_orden: string | null
          id: number | null
          instrumento: string | null
          isfut: boolean | null
          mercado: string | null
          origen: Database["public"]["Enums"]["origen_calif"] | null
          secuencia_evento: number | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "calificaciones_calificacion_oficial_id_fkey"
            columns: ["calificacion_oficial_id"]
            isOneToOne: false
            referencedRelation: "calificaciones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_calificacion_oficial_id_fkey"
            columns: ["calificacion_oficial_id"]
            isOneToOne: false
            referencedRelation: "v_calificaciones_vigentes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_calificacion_oficial_id_fkey"
            columns: ["calificacion_oficial_id"]
            isOneToOne: false
            referencedRelation: "v_grilla_calificaciones"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_corredor_id_fkey"
            columns: ["corredor_id"]
            isOneToOne: false
            referencedRelation: "corredores"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_instrumento_fkey"
            columns: ["instrumento"]
            isOneToOne: false
            referencedRelation: "instrumentos"
            referencedColumns: ["nemo"]
          },
          {
            foreignKeyName: "calificaciones_mercado_fkey"
            columns: ["mercado"]
            isOneToOne: false
            referencedRelation: "mercados"
            referencedColumns: ["codigo"]
          },
        ]
      }
      v_grilla_calificaciones: {
        Row: {
          corredor_id: number | null
          descripcion: string | null
          ejercicio: number | null
          f08: number | null
          f09: number | null
          f10: number | null
          f11: number | null
          f12: number | null
          f13: number | null
          f14: number | null
          f15: number | null
          f16: number | null
          f17: number | null
          f18: number | null
          f19: number | null
          f20: number | null
          f21: number | null
          f22: number | null
          f23: number | null
          f24: number | null
          f25: number | null
          f26: number | null
          f27: number | null
          f28: number | null
          f29: number | null
          f30: number | null
          f31: number | null
          f32: number | null
          f33: number | null
          f34: number | null
          f35: number | null
          f36: number | null
          f37: number | null
          factor_actualizacion: number | null
          fecha_pago: string | null
          id: number | null
          instrumento: string | null
          isfut: boolean | null
          mercado: string | null
          origen: Database["public"]["Enums"]["origen_calif"] | null
          secuencia_evento: number | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "calificaciones_corredor_id_fkey"
            columns: ["corredor_id"]
            isOneToOne: false
            referencedRelation: "corredores"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calificaciones_instrumento_fkey"
            columns: ["instrumento"]
            isOneToOne: false
            referencedRelation: "instrumentos"
            referencedColumns: ["nemo"]
          },
          {
            foreignKeyName: "calificaciones_mercado_fkey"
            columns: ["mercado"]
            isOneToOne: false
            referencedRelation: "mercados"
            referencedColumns: ["codigo"]
          },
        ]
      }
    }
    Functions: {
      admin_cerrar_sesiones: { Args: { p_usuario: string }; Returns: number }
      admin_desactivar_usuario: {
        Args: { p_usuario: string }
        Returns: undefined
      }
      ajustar_calificacion_oficial: {
        Args: {
          p_descripcion?: string
          p_factores?: Json
          p_oficial_id: number
        }
        Returns: number
      }
      bitacora_llave_vigente: {
        Args: {
          p_campo: string
          p_fila: Omit<
            Database["public"]["Tables"]["bitacora"]["Row"],
            Database["public"]["Tables"]["bitacora"]["ComputedFields"]
          >
        }
        Returns: string
      }
      calcular_factores: {
        Args: { p_montos: Json }
        Returns: {
          columna: number
          factor: number
          monto: number
        }[]
      }
      descartar_carga_preparada: {
        Args: { p_carga: string }
        Returns: undefined
      }
      eliminar_calificacion: {
        Args: { p_id: number; p_version: string }
        Returns: undefined
      }
      es_admin: { Args: Record<PropertyKey, never>; Returns: boolean }
      es_analista: { Args: Record<PropertyKey, never>; Returns: boolean }
      es_auditor: { Args: Record<PropertyKey, never>; Returns: boolean }
      fn_foto_calificacion: { Args: { p_id: number }; Returns: Json }
      grabar_carga_factores: {
        Args: { p_filas: Json; p_nombre_archivo: string; p_ruta: string }
        Returns: Json
      }
      grabar_carga_preparada: {
        Args: {
          p_carga: string
          p_nombre_archivo: string
          p_ruta: string
          p_total: number
        }
        Returns: Json
      }
      ingresar_por_factores: {
        Args: { p_cabecera: Json; p_factores: Json }
        Returns: number
      }
      ingresar_por_montos: {
        Args: { p_cabecera: Json; p_montos: Json }
        Returns: number
      }
      json_numeros_exactos: { Args: { p: Json }; Returns: Json }
      limite_inactividad: { Args: Record<PropertyKey, never>; Returns: string }
      mi_corredor: { Args: Record<PropertyKey, never>; Returns: number }
      mi_rol: {
        Args: Record<PropertyKey, never>
        Returns: Database["public"]["Enums"]["rol_usuario"]
      }
      modificar_por_factores: {
        Args: { p_cambios: Json; p_factores: Json; p_id: number }
        Returns: number
      }
      modificar_por_montos: {
        Args: { p_cambios: Json; p_id: number; p_montos: Json }
        Returns: number
      }
      pagina_carga_montos: {
        Args: { p_cantidad: number; p_carga: string; p_desde: number }
        Returns: Json
      }
      preparar_lote_montos: {
        Args: { p_carga: string; p_filas: Json; p_inicio: number }
        Returns: Json
      }
      publicar_por_factores: {
        Args: { p_cabecera: Json; p_factores: Json }
        Returns: Json
      }
      publicar_por_montos: {
        Args: { p_cabecera: Json; p_montos: Json }
        Returns: Json
      }
      registrar_actividad: {
        Args: { p_actividad?: boolean; p_navegador?: string }
        Returns: Json
      }
      registrar_consentimiento: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      revisar_carga_preparada: { Args: { p_carga: string }; Returns: Json }
      rut_valido: { Args: { p_rut: string }; Returns: boolean }
      sesion_vigente: { Args: Record<PropertyKey, never>; Returns: boolean }
      validar_carga_factores: { Args: { p_filas: Json }; Returns: Json }
      validar_factores: { Args: { p_factores: Json }; Returns: undefined }
      validar_montos: { Args: { p_montos: Json }; Returns: undefined }
    }
    Enums: {
      origen_calif: "SISTEMA" | "MANUAL" | "ARCHIVO"
      rol_usuario: "analista" | "administrador" | "auditor"
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {
      origen_calif: ["SISTEMA", "MANUAL", "ARCHIVO"],
      rol_usuario: ["analista", "administrador", "auditor"],
    },
  },
} as const
