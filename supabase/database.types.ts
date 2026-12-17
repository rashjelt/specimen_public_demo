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
      blood_pressure_readings: {
        Row: {
          change_xid: number
          created_at: string
          diastolic: number
          id: string
          measured_at: string
          note: string | null
          pulse: number | null
          source: string
          systolic: number
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          diastolic: number
          id?: string
          measured_at: string
          note?: string | null
          pulse?: number | null
          source?: string
          systolic: number
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          created_at?: string
          diastolic?: number
          id?: string
          measured_at?: string
          note?: string | null
          pulse?: number | null
          source?: string
          systolic?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      body_weights: {
        Row: {
          change_xid: number
          created_at: string
          id: string
          kg: number
          measured_at: string
          source: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          id?: string
          kg: number
          measured_at?: string
          source?: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          created_at?: string
          id?: string
          kg?: number
          measured_at?: string
          source?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      daily_goals: {
        Row: {
          activity_kcal: number
          activity_source: string | null
          adjustment_kcal: number | null
          baseline_kcal: number
          change_xid: number
          day: string
          deficit_kcal: number
          digestion_kcal: number | null
          kind: string
          protein_g: number | null
          resting_from: string | null
          resting_kcal: number | null
          total_kcal: number
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          activity_kcal: number
          activity_source?: string | null
          adjustment_kcal?: number | null
          baseline_kcal: number
          change_xid?: number
          day: string
          deficit_kcal: number
          digestion_kcal?: number | null
          kind: string
          protein_g?: number | null
          resting_from?: string | null
          resting_kcal?: number | null
          total_kcal: number
          updated_at?: string
          user_id?: string
        }
        Update: {
          activity_kcal?: number
          activity_source?: string | null
          adjustment_kcal?: number | null
          baseline_kcal?: number
          change_xid?: number
          day?: string
          deficit_kcal?: number
          digestion_kcal?: number | null
          kind?: string
          protein_g?: number | null
          resting_from?: string | null
          resting_kcal?: number | null
          total_kcal?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      deleted_records: {
        Row: {
          change_xid: number
          deleted_at: string
          pk: NonNullable<Json>
          table_name: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid: number
          deleted_at?: string
          pk: NonNullable<Json>
          table_name: string
          user_id: string
        }
        Update: {
          change_xid?: number
          deleted_at?: string
          pk?: NonNullable<Json>
          table_name?: string
          user_id?: string
        }
        Relationships: []
      }
      exercises: {
        Row: {
          change_xid: number
          created_at: string
          equipment: string
          id: string
          increment_kg: number
          is_dumbbell: boolean
          muscle_group: string
          name: string
          note: string | null
          rest_seconds: number
          secondary_muscles: string[] | null
          secondary_shares: Json | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          equipment: string
          id?: string
          increment_kg?: number
          is_dumbbell?: boolean
          muscle_group: string
          name: string
          note?: string | null
          rest_seconds?: number
          secondary_muscles?: string[] | null
          secondary_shares?: Json | null
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          created_at?: string
          equipment?: string
          id?: string
          increment_kg?: number
          is_dumbbell?: boolean
          muscle_group?: string
          name?: string
          note?: string | null
          rest_seconds?: number
          secondary_muscles?: string[] | null
          secondary_shares?: Json | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      food_day_marks: {
        Row: {
          change_xid: number
          day: string
          status: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          day: string
          status: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          day?: string
          status?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      food_entries: {
        Row: {
          change_xid: number
          created_at: string
          day: string
          eaten_at: string | null
          id: string
          meal_id: string | null
          name: string
          routine: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          day: string
          eaten_at?: string | null
          id?: string
          meal_id?: string | null
          name: string
          routine?: string | null
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          created_at?: string
          day?: string
          eaten_at?: string | null
          id?: string
          meal_id?: string | null
          name?: string
          routine?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "food_entries_meal_id_fkey"
            columns: ["meal_id"]
            isOneToOne: false
            referencedRelation: "meals"
            referencedColumns: ["id"]
          },
        ]
      }
      food_entry_items: {
        Row: {
          abv: number | null
          brand: string | null
          carbs_100g: number
          change_xid: number
          entry_id: string
          fat_100g: number
          fiber_100g: number | null
          food_id: string | null
          grams: number
          id: string
          kcal_100g: number
          micros_100: NonNullable<Json>
          name: string
          position: number
          protein_100g: number
          serving: number | null
          substance: string | null
          unit: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          abv?: number | null
          brand?: string | null
          carbs_100g: number
          change_xid?: number
          entry_id: string
          fat_100g: number
          fiber_100g?: number | null
          food_id?: string | null
          grams: number
          id?: string
          kcal_100g: number
          micros_100?: NonNullable<Json>
          name: string
          position?: number
          protein_100g: number
          serving?: number | null
          substance?: string | null
          unit?: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          abv?: number | null
          brand?: string | null
          carbs_100g?: number
          change_xid?: number
          entry_id?: string
          fat_100g?: number
          fiber_100g?: number | null
          food_id?: string | null
          grams?: number
          id?: string
          kcal_100g?: number
          micros_100?: NonNullable<Json>
          name?: string
          position?: number
          protein_100g?: number
          serving?: number | null
          substance?: string | null
          unit?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "food_entry_items_entry_id_fkey"
            columns: ["entry_id"]
            isOneToOne: false
            referencedRelation: "food_entries"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "food_entry_items_food_id_fkey"
            columns: ["food_id"]
            isOneToOne: false
            referencedRelation: "foods"
            referencedColumns: ["id"]
          },
        ]
      }
      foods: {
        Row: {
          abv: number | null
          affects_sleep_hours: number | null
          archived: boolean
          barcode: string | null
          brand: string | null
          carbs_100g: number
          catalog_source: string | null
          change_xid: number
          created_at: string
          default_grams: number | null
          deleted_at: string | null
          fat_100g: number
          fiber_100g: number | null
          half_life_hours: number | null
          id: string
          in_insights: boolean
          kcal_100g: number
          kcal_auto: boolean
          micros: NonNullable<Json>
          name: string
          protein_100g: number
          recipe: Json | null
          serving: number | null
          sleep_effect: string | null
          substance: string | null
          unit: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          abv?: number | null
          affects_sleep_hours?: number | null
          archived?: boolean
          barcode?: string | null
          brand?: string | null
          carbs_100g?: number
          catalog_source?: string | null
          change_xid?: number
          created_at?: string
          default_grams?: number | null
          deleted_at?: string | null
          fat_100g?: number
          fiber_100g?: number | null
          half_life_hours?: number | null
          id?: string
          in_insights?: boolean
          kcal_100g: number
          kcal_auto?: boolean
          micros?: NonNullable<Json>
          name: string
          protein_100g?: number
          recipe?: Json | null
          serving?: number | null
          sleep_effect?: string | null
          substance?: string | null
          unit?: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          abv?: number | null
          affects_sleep_hours?: number | null
          archived?: boolean
          barcode?: string | null
          brand?: string | null
          carbs_100g?: number
          catalog_source?: string | null
          change_xid?: number
          created_at?: string
          default_grams?: number | null
          deleted_at?: string | null
          fat_100g?: number
          fiber_100g?: number | null
          half_life_hours?: number | null
          id?: string
          in_insights?: boolean
          kcal_100g?: number
          kcal_auto?: boolean
          micros?: NonNullable<Json>
          name?: string
          protein_100g?: number
          recipe?: Json | null
          serving?: number | null
          sleep_effect?: string | null
          substance?: string | null
          unit?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      foods_history: {
        Row: {
          data: NonNullable<Json>
          food_id: string
          id: string
          replaced_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          data: NonNullable<Json>
          food_id: string
          id?: string
          replaced_at?: string
          user_id: string
        }
        Update: {
          data?: NonNullable<Json>
          food_id?: string
          id?: string
          replaced_at?: string
          user_id?: string
        }
        Relationships: []
      }
      health_daily: {
        Row: {
          active_kcal: number | null
          basal_kcal: number | null
          change_xid: number
          day: string
          source: string
          steps: number | null
          synced_at: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          active_kcal?: number | null
          basal_kcal?: number | null
          change_xid?: number
          day: string
          source?: string
          steps?: number | null
          synced_at?: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          active_kcal?: number | null
          basal_kcal?: number | null
          change_xid?: number
          day?: string
          source?: string
          steps?: number | null
          synced_at?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      hrv_samples: {
        Row: {
          change_xid: number
          measured_at: string
          ms: number
          source: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          measured_at: string
          ms: number
          source?: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          measured_at?: string
          ms?: number
          source?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      intake_entries: {
        Row: {
          change_xid: number
          content: NonNullable<Json>
          created_at: string
          dose: number
          id: string
          name: string
          product_id: string | null
          routine: string | null
          strength: number | null
          strength_unit: string | null
          substance: string
          taken_at: string
          unit: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          content?: NonNullable<Json>
          created_at?: string
          dose: number
          id?: string
          name: string
          product_id?: string | null
          routine?: string | null
          strength?: number | null
          strength_unit?: string | null
          substance: string
          taken_at: string
          unit: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          content?: NonNullable<Json>
          created_at?: string
          dose?: number
          id?: string
          name?: string
          product_id?: string | null
          routine?: string | null
          strength?: number | null
          strength_unit?: string | null
          substance?: string
          taken_at?: string
          unit?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "intake_entries_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "intake_products"
            referencedColumns: ["id"]
          },
        ]
      }
      intake_products: {
        Row: {
          affects_sleep_hours: number | null
          archived: boolean
          change_xid: number
          content: NonNullable<Json>
          created_at: string
          default_dose: number
          deleted_at: string | null
          half_life_hours: number | null
          id: string
          in_insights: boolean
          name: string
          position: number
          sleep_effect: string | null
          strength: number | null
          strength_unit: string | null
          substance: string
          unit: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          affects_sleep_hours?: number | null
          archived?: boolean
          change_xid?: number
          content?: NonNullable<Json>
          created_at?: string
          default_dose?: number
          deleted_at?: string | null
          half_life_hours?: number | null
          id?: string
          in_insights?: boolean
          name: string
          position?: number
          sleep_effect?: string | null
          strength?: number | null
          strength_unit?: string | null
          substance: string
          unit: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          affects_sleep_hours?: number | null
          archived?: boolean
          change_xid?: number
          content?: NonNullable<Json>
          created_at?: string
          default_dose?: number
          deleted_at?: string | null
          half_life_hours?: number | null
          id?: string
          in_insights?: boolean
          name?: string
          position?: number
          sleep_effect?: string | null
          strength?: number | null
          strength_unit?: string | null
          substance?: string
          unit?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      intake_products_history: {
        Row: {
          data: NonNullable<Json>
          id: string
          product_id: string
          replaced_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          data: NonNullable<Json>
          id?: string
          product_id: string
          replaced_at?: string
          user_id: string
        }
        Update: {
          data?: NonNullable<Json>
          id?: string
          product_id?: string
          replaced_at?: string
          user_id?: string
        }
        Relationships: []
      }
      intake_routine_items: {
        Row: {
          change_xid: number
          created_at: string
          food_id: string | null
          id: string
          position: number
          product_id: string | null
          routine: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          food_id?: string | null
          id?: string
          position?: number
          product_id?: string | null
          routine: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          created_at?: string
          food_id?: string | null
          id?: string
          position?: number
          product_id?: string | null
          routine?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "intake_routine_items_food_id_fkey"
            columns: ["food_id"]
            isOneToOne: false
            referencedRelation: "foods"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "intake_routine_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "intake_products"
            referencedColumns: ["id"]
          },
        ]
      }
      intake_routine_schedules: {
        Row: {
          change_xid: number
          created_at: string
          every_days: number
          food_id: string | null
          id: string
          product_id: string | null
          start_day: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          every_days: number
          food_id?: string | null
          id?: string
          product_id?: string | null
          start_day: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          created_at?: string
          every_days?: number
          food_id?: string | null
          id?: string
          product_id?: string | null
          start_day?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "intake_routine_schedules_food_id_fkey"
            columns: ["food_id"]
            isOneToOne: false
            referencedRelation: "foods"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "intake_routine_schedules_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "intake_products"
            referencedColumns: ["id"]
          },
        ]
      }
      intake_routine_skips: {
        Row: {
          change_xid: number
          created_at: string
          day: string
          food_id: string | null
          id: string
          name: string | null
          product_id: string | null
          routine: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          day: string
          food_id?: string | null
          id?: string
          name?: string | null
          product_id?: string | null
          routine: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          created_at?: string
          day?: string
          food_id?: string | null
          id?: string
          name?: string | null
          product_id?: string | null
          routine?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "intake_routine_skips_food_id_fkey"
            columns: ["food_id"]
            isOneToOne: false
            referencedRelation: "foods"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "intake_routine_skips_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "intake_products"
            referencedColumns: ["id"]
          },
        ]
      }
      meal_items: {
        Row: {
          change_xid: number
          food_id: string
          grams: number
          id: string
          meal_id: string
          position: number
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          food_id: string
          grams: number
          id?: string
          meal_id: string
          position?: number
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          food_id?: string
          grams?: number
          id?: string
          meal_id?: string
          position?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "meal_items_food_id_fkey"
            columns: ["food_id"]
            isOneToOne: false
            referencedRelation: "foods"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "meal_items_meal_id_fkey"
            columns: ["meal_id"]
            isOneToOne: false
            referencedRelation: "meals"
            referencedColumns: ["id"]
          },
        ]
      }
      meal_suggestions: {
        Row: {
          active_so_far: number | null
          activity_through: string | null
          bedtime_min: number | null
          change_xid: number
          correction: number | null
          created_at: string
          day: string
          entry_id: string | null
          expected_raw: number | null
          goal_by_bedtime: number | null
          id: string
          items: NonNullable<Json>
          kcal: number
          kcal_left: number | null
          meal_id: string | null
          name: string
          protein_g: number
          protein_left_g: number | null
          status: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          active_so_far?: number | null
          activity_through?: string | null
          bedtime_min?: number | null
          change_xid?: number
          correction?: number | null
          created_at?: string
          day: string
          entry_id?: string | null
          expected_raw?: number | null
          goal_by_bedtime?: number | null
          id: string
          items: NonNullable<Json>
          kcal: number
          kcal_left?: number | null
          meal_id?: string | null
          name: string
          protein_g: number
          protein_left_g?: number | null
          status: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          active_so_far?: number | null
          activity_through?: string | null
          bedtime_min?: number | null
          change_xid?: number
          correction?: number | null
          created_at?: string
          day?: string
          entry_id?: string | null
          expected_raw?: number | null
          goal_by_bedtime?: number | null
          id?: string
          items?: NonNullable<Json>
          kcal?: number
          kcal_left?: number | null
          meal_id?: string | null
          name?: string
          protein_g?: number
          protein_left_g?: number | null
          status?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "meal_suggestions_meal_id_fkey"
            columns: ["meal_id"]
            isOneToOne: false
            referencedRelation: "meals"
            referencedColumns: ["id"]
          },
        ]
      }
      meals: {
        Row: {
          archived: boolean
          change_xid: number
          created_at: string
          id: string
          name: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          archived?: boolean
          change_xid?: number
          created_at?: string
          id?: string
          name: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          archived?: boolean
          change_xid?: number
          created_at?: string
          id?: string
          name?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      nights: {
        Row: {
          change_xid: number
          confirmed_at: string | null
          created_at: string
          day: string
          end_at: string | null
          end_source: string | null
          ended_at: string | null
          id: string
          no_sleep: boolean
          resumed_at: string | null
          started_at: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          confirmed_at?: string | null
          created_at?: string
          day: string
          end_at?: string | null
          end_source?: string | null
          ended_at?: string | null
          id?: string
          no_sleep?: boolean
          resumed_at?: string | null
          started_at: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          confirmed_at?: string | null
          created_at?: string
          day?: string
          end_at?: string | null
          end_source?: string | null
          ended_at?: string | null
          id?: string
          no_sleep?: boolean
          resumed_at?: string | null
          started_at?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      nutrition_targets: {
        Row: {
          change_xid: number
          daily_kcal: number | null
          daily_protein_g: number | null
          deficit_kcal: number
          updated_at: string
          user_id: string
          weekly_kcal: number | null
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          daily_kcal?: number | null
          daily_protein_g?: number | null
          deficit_kcal?: number
          updated_at?: string
          user_id?: string
          weekly_kcal?: number | null
        }
        Update: {
          change_xid?: number
          daily_kcal?: number | null
          daily_protein_g?: number | null
          deficit_kcal?: number
          updated_at?: string
          user_id?: string
          weekly_kcal?: number | null
        }
        Relationships: []
      }
      nutrition_targets_history: {
        Row: {
          change_xid: number
          changed_at: string
          data: NonNullable<Json>
          id: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          changed_at?: string
          data: NonNullable<Json>
          id?: string
          updated_at?: string
          user_id: string
        }
        Update: {
          change_xid?: number
          changed_at?: string
          data?: NonNullable<Json>
          id?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      oura_connection: {
        Row: {
          activity_backfill_at: string | null
          change_xid: number
          connected_at: string
          history_done_at: string | null
          history_from: string | null
          last_error: string | null
          last_sync_at: string | null
          sync_started_at: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          activity_backfill_at?: string | null
          change_xid?: number
          connected_at?: string
          history_done_at?: string | null
          history_from?: string | null
          last_error?: string | null
          last_sync_at?: string | null
          sync_started_at?: string | null
          updated_at?: string
          user_id?: string
        }
        Update: {
          activity_backfill_at?: string | null
          change_xid?: number
          connected_at?: string
          history_done_at?: string | null
          history_from?: string | null
          last_error?: string | null
          last_sync_at?: string | null
          sync_started_at?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      oura_daily: {
        Row: {
          active_kcal: number | null
          activity_halfhours: Json | null
          activity_score: number | null
          activity_through: string | null
          avg_hr: number | null
          bedtime_end: string | null
          bedtime_start: string | null
          change_xid: number
          class_5_min: string | null
          day: string
          deep_s: number | null
          efficiency: number | null
          flat_stretches: Json | null
          hrv_avg: number | null
          latency_s: number | null
          light_s: number | null
          lowest_hr: number | null
          non_wear_s: number | null
          raw: NonNullable<Json>
          readiness_score: number | null
          rem_s: number | null
          sleep_score: number | null
          steps: number | null
          synced_at: string
          temp_deviation: number | null
          time_in_bed_s: number | null
          total_kcal: number | null
          total_sleep_s: number | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          active_kcal?: number | null
          activity_halfhours?: Json | null
          activity_score?: number | null
          activity_through?: string | null
          avg_hr?: number | null
          bedtime_end?: string | null
          bedtime_start?: string | null
          change_xid?: number
          class_5_min?: string | null
          day: string
          deep_s?: number | null
          efficiency?: number | null
          flat_stretches?: Json | null
          hrv_avg?: number | null
          latency_s?: number | null
          light_s?: number | null
          lowest_hr?: number | null
          non_wear_s?: number | null
          raw?: NonNullable<Json>
          readiness_score?: number | null
          rem_s?: number | null
          sleep_score?: number | null
          steps?: number | null
          synced_at?: string
          temp_deviation?: number | null
          time_in_bed_s?: number | null
          total_kcal?: number | null
          total_sleep_s?: number | null
          updated_at?: string
          user_id?: string
        }
        Update: {
          active_kcal?: number | null
          activity_halfhours?: Json | null
          activity_score?: number | null
          activity_through?: string | null
          avg_hr?: number | null
          bedtime_end?: string | null
          bedtime_start?: string | null
          change_xid?: number
          class_5_min?: string | null
          day?: string
          deep_s?: number | null
          efficiency?: number | null
          flat_stretches?: Json | null
          hrv_avg?: number | null
          latency_s?: number | null
          light_s?: number | null
          lowest_hr?: number | null
          non_wear_s?: number | null
          raw?: NonNullable<Json>
          readiness_score?: number | null
          rem_s?: number | null
          sleep_score?: number | null
          steps?: number | null
          synced_at?: string
          temp_deviation?: number | null
          time_in_bed_s?: number | null
          total_kcal?: number | null
          total_sleep_s?: number | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      oura_documents: {
        Row: {
          data: NonNullable<Json>
          day: string | null
          end_at: string | null
          id: string
          kind: string
          oura_id: string
          start_at: string | null
          synced_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          data: NonNullable<Json>
          day?: string | null
          end_at?: string | null
          id?: string
          kind: string
          oura_id: string
          start_at?: string | null
          synced_at?: string
          user_id?: string
        }
        Update: {
          data?: NonNullable<Json>
          day?: string | null
          end_at?: string | null
          id?: string
          kind?: string
          oura_id?: string
          start_at?: string | null
          synced_at?: string
          user_id?: string
        }
        Relationships: []
      }
      oura_oauth_states: {
        Row: {
          code_verifier: string
          created_at: string
          redirect_uri: string
          state: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          code_verifier: string
          created_at?: string
          redirect_uri: string
          state: string
          user_id: string
        }
        Update: {
          code_verifier?: string
          created_at?: string
          redirect_uri?: string
          state?: string
          user_id?: string
        }
        Relationships: []
      }
      oura_tokens: {
        Row: {
          access_token: string
          expires_at: string
          refresh_token: string
          refreshing_until: string | null
          scope: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          access_token: string
          expires_at: string
          refresh_token: string
          refreshing_until?: string | null
          scope?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          access_token?: string
          expires_at?: string
          refresh_token?: string
          refreshing_until?: string | null
          scope?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      photo_settings: {
        Row: {
          change_xid: number
          cycle_start: string | null
          frequency: string
          photo_day_from: string | null
          photo_day_to: string | null
          poses: string[]
          reminder_time: string
          reminder_weekday: number
          second_weekday: number
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          cycle_start?: string | null
          frequency?: string
          photo_day_from?: string | null
          photo_day_to?: string | null
          poses?: string[]
          reminder_time?: string
          reminder_weekday?: number
          second_weekday?: number
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          cycle_start?: string | null
          frequency?: string
          photo_day_from?: string | null
          photo_day_to?: string | null
          poses?: string[]
          reminder_time?: string
          reminder_weekday?: number
          second_weekday?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      profile: {
        Row: {
          accent_color: string | null
          alcohol_on_substances: boolean
          birth_date: string | null
          caffeine_free_level: string
          caffeine_half_life_at: string | null
          caffeine_half_life_h: number | null
          caffeine_half_life_own_h: number | null
          caffeine_half_life_source: string
          change_xid: number
          height_cm: number | null
          rest_after_last_set: boolean
          sex: string | null
          show_blood_pressure: boolean
          show_caffeine: boolean
          show_micros_missing: boolean
          show_nicotine: boolean
          show_night_out: boolean
          show_photos: boolean
          show_rir: boolean
          show_supplements: boolean
          supplement_daily: boolean
          today_am: boolean
          today_am_until: number
          today_pm: boolean
          today_pm_from: number
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          accent_color?: string | null
          alcohol_on_substances?: boolean
          birth_date?: string | null
          caffeine_free_level?: string
          caffeine_half_life_at?: string | null
          caffeine_half_life_h?: number | null
          caffeine_half_life_own_h?: number | null
          caffeine_half_life_source?: string
          change_xid?: number
          height_cm?: number | null
          rest_after_last_set?: boolean
          sex?: string | null
          show_blood_pressure?: boolean
          show_caffeine?: boolean
          show_micros_missing?: boolean
          show_nicotine?: boolean
          show_night_out?: boolean
          show_photos?: boolean
          show_rir?: boolean
          show_supplements?: boolean
          supplement_daily?: boolean
          today_am?: boolean
          today_am_until?: number
          today_pm?: boolean
          today_pm_from?: number
          updated_at?: string
          user_id?: string
        }
        Update: {
          accent_color?: string | null
          alcohol_on_substances?: boolean
          birth_date?: string | null
          caffeine_free_level?: string
          caffeine_half_life_at?: string | null
          caffeine_half_life_h?: number | null
          caffeine_half_life_own_h?: number | null
          caffeine_half_life_source?: string
          change_xid?: number
          height_cm?: number | null
          rest_after_last_set?: boolean
          sex?: string | null
          show_blood_pressure?: boolean
          show_caffeine?: boolean
          show_micros_missing?: boolean
          show_nicotine?: boolean
          show_night_out?: boolean
          show_photos?: boolean
          show_rir?: boolean
          show_supplements?: boolean
          supplement_daily?: boolean
          today_am?: boolean
          today_am_until?: number
          today_pm?: boolean
          today_pm_from?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      profile_history: {
        Row: {
          change_xid: number
          changed_at: string
          data: NonNullable<Json>
          id: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          changed_at?: string
          data: NonNullable<Json>
          id?: string
          updated_at?: string
          user_id: string
        }
        Update: {
          change_xid?: number
          changed_at?: string
          data?: NonNullable<Json>
          id?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      progress_photos: {
        Row: {
          change_xid: number
          created_at: string
          day: string
          height: number
          id: string
          path: string
          pose: string
          taken_at: string
          thumb_path: string
          updated_at: string
          user_id: string
          width: number
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          day: string
          height: number
          id?: string
          path: string
          pose: string
          taken_at?: string
          thumb_path: string
          updated_at?: string
          user_id?: string
          width: number
        }
        Update: {
          change_xid?: number
          created_at?: string
          day?: string
          height?: number
          id?: string
          path?: string
          pose?: string
          taken_at?: string
          thumb_path?: string
          updated_at?: string
          user_id?: string
          width?: number
        }
        Relationships: []
      }
      resting_hr: {
        Row: {
          bpm: number
          change_xid: number
          created_at: string
          id: string
          measured_at: string
          source: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          bpm: number
          change_xid?: number
          created_at?: string
          id?: string
          measured_at: string
          source?: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          bpm?: number
          change_xid?: number
          created_at?: string
          id?: string
          measured_at?: string
          source?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      runs: {
        Row: {
          active_kcal: number | null
          avg_hr: number | null
          change_xid: number
          created_at: string
          distance_m: number
          duration_s: number
          ended_at: string | null
          id: string
          max_hr: number | null
          oura_id: string | null
          source: string
          started_at: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          active_kcal?: number | null
          avg_hr?: number | null
          change_xid?: number
          created_at?: string
          distance_m: number
          duration_s: number
          ended_at?: string | null
          id?: string
          max_hr?: number | null
          oura_id?: string | null
          source?: string
          started_at: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          active_kcal?: number | null
          avg_hr?: number | null
          change_xid?: number
          created_at?: string
          distance_m?: number
          duration_s?: number
          ended_at?: string | null
          id?: string
          max_hr?: number | null
          oura_id?: string | null
          source?: string
          started_at?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      sets: {
        Row: {
          change_xid: number
          created_at: string
          done_at: string | null
          exercise_id: string
          id: string
          is_warmup: boolean
          position: number
          reps: number
          rir: number | null
          session_id: string
          updated_at: string
          user_id: string
          weight_kg: number
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          done_at?: string | null
          exercise_id: string
          id?: string
          is_warmup?: boolean
          position?: number
          reps: number
          rir?: number | null
          session_id: string
          updated_at?: string
          user_id?: string
          weight_kg: number
        }
        Update: {
          change_xid?: number
          created_at?: string
          done_at?: string | null
          exercise_id?: string
          id?: string
          is_warmup?: boolean
          position?: number
          reps?: number
          rir?: number | null
          session_id?: string
          updated_at?: string
          user_id?: string
          weight_kg?: number
        }
        Relationships: [
          {
            foreignKeyName: "sets_exercise_id_fkey"
            columns: ["exercise_id"]
            isOneToOne: false
            referencedRelation: "exercises"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sets_session_id_fkey"
            columns: ["session_id"]
            isOneToOne: false
            referencedRelation: "workout_sessions"
            referencedColumns: ["id"]
          },
        ]
      }
      sleep_segments: {
        Row: {
          change_xid: number
          end_at: string
          source: string
          stage: string
          start_at: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          end_at: string
          source?: string
          stage: string
          start_at: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          end_at?: string
          source?: string
          stage?: string
          start_at?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      sync_horizon: {
        Row: {
          pruned_through: number
          user_id: string
        }
        ComputedFields: never
        Insert: {
          pruned_through: number
          user_id: string
        }
        Update: {
          pruned_through?: number
          user_id?: string
        }
        Relationships: []
      }
      template_exercises: {
        Row: {
          change_xid: number
          exercise_id: string
          id: string
          position: number
          rep_high: number
          rep_low: number
          target_sets: number
          template_id: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          exercise_id: string
          id?: string
          position?: number
          rep_high?: number
          rep_low?: number
          target_sets?: number
          template_id: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          exercise_id?: string
          id?: string
          position?: number
          rep_high?: number
          rep_low?: number
          target_sets?: number
          template_id?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "template_exercises_exercise_id_fkey"
            columns: ["exercise_id"]
            isOneToOne: false
            referencedRelation: "exercises"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "template_exercises_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "workout_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      watch_readings: {
        Row: {
          change_xid: number
          created_at: string
          device: string | null
          ended_at: string | null
          id: string
          kind: string
          measured_at: string
          updated_at: string
          user_id: string
          value: number
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          device?: string | null
          ended_at?: string | null
          id: string
          kind: string
          measured_at: string
          updated_at?: string
          user_id?: string
          value: number
        }
        Update: {
          change_xid?: number
          created_at?: string
          device?: string | null
          ended_at?: string | null
          id?: string
          kind?: string
          measured_at?: string
          updated_at?: string
          user_id?: string
          value?: number
        }
        Relationships: []
      }
      workout_sessions: {
        Row: {
          change_xid: number
          created_at: string
          exercise_ids: string[] | null
          finished_at: string | null
          id: string
          notes: string | null
          performed_at: string
          plan: Json | null
          started_at: string | null
          template_id: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          change_xid?: number
          created_at?: string
          exercise_ids?: string[] | null
          finished_at?: string | null
          id?: string
          notes?: string | null
          performed_at?: string
          plan?: Json | null
          started_at?: string | null
          template_id?: string | null
          updated_at?: string
          user_id?: string
        }
        Update: {
          change_xid?: number
          created_at?: string
          exercise_ids?: string[] | null
          finished_at?: string | null
          id?: string
          notes?: string | null
          performed_at?: string
          plan?: Json | null
          started_at?: string | null
          template_id?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "workout_sessions_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "workout_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      workout_templates: {
        Row: {
          archived: boolean
          change_xid: number
          created_at: string
          id: string
          name: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          archived?: boolean
          change_xid?: number
          created_at?: string
          id?: string
          name: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          archived?: boolean
          change_xid?: number
          created_at?: string
          id?: string
          name?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      workouts: {
        Row: {
          active_kcal: number | null
          activity: string
          avg_hr: number | null
          change_xid: number
          created_at: string
          distance_m: number | null
          duration_s: number
          ended_at: string | null
          id: string
          intensity: string | null
          kind: string
          max_hr: number | null
          oura_id: string | null
          source: string
          started_at: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          active_kcal?: number | null
          activity: string
          avg_hr?: number | null
          change_xid?: number
          created_at?: string
          distance_m?: number | null
          duration_s: number
          ended_at?: string | null
          id?: string
          intensity?: string | null
          kind: string
          max_hr?: number | null
          oura_id?: string | null
          source: string
          started_at: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          active_kcal?: number | null
          activity?: string
          avg_hr?: number | null
          change_xid?: number
          created_at?: string
          distance_m?: number | null
          duration_s?: number
          ended_at?: string | null
          id?: string
          intensity?: string | null
          kind?: string
          max_hr?: number | null
          oura_id?: string | null
          source?: string
          started_at?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      add_template_exercise: {
        Args: {
          p_equipment: string
          p_increment_kg: number
          p_is_dumbbell: boolean
          p_muscle_group: string
          p_name: string
          p_rep_high: number
          p_rep_low: number
          p_secondary_muscles: string[]
          p_target_sets: number
          p_template_id: string
        }
        Returns: string
      }
      change_template_exercise: {
        Args: {
          p_from: string
          p_id?: string
          p_template_id: string
          p_to: string
        }
        Returns: undefined
      }
      child_id: { Args: { p_item: Json }; Returns: string }
      delete_exercise_if_unused: { Args: { p_id: string }; Returns: undefined }
      delete_night: {
        Args: { p_boundary: string; p_id: string }
        Returns: undefined
      }
      delete_substance: {
        Args: { p_id: string; p_kind: string }
        Returns: undefined
      }
      exercise_shares_ok: {
        Args: { p_secondary: string[]; p_shares: Json }
        Returns: boolean
      }
      import_sessions: { Args: { p_sessions: Json }; Returns: number }
      log_food_entry: {
        Args: {
          p_created_at?: string
          p_day: string
          p_eaten_at: string
          p_id?: string
          p_items: Json
          p_meal_id: string
          p_name: string
          p_routine?: string
        }
        Returns: string
      }
      move_template_exercise: {
        Args: { p_dir: number; p_id: string }
        Returns: undefined
      }
      prune_deleted_records: { Args: { p_user_id: string }; Returns: undefined }
      purge_deleted_substances: {
        Args: { p_user_id: string }
        Returns: undefined
      }
      save_food: {
        Args: {
          p_fix_past?: boolean
          p_food: Json
          p_id: string
          p_place?: boolean
          p_routine_item_id?: string
        }
        Returns: string
      }
      save_intake_product: {
        Args: {
          p_content: Json
          p_default_dose: number
          p_fix_past?: boolean
          p_id: string
          p_name: string
          p_strength: number
          p_strength_unit: string
          p_substance: string
          p_unit: string
        }
        Returns: undefined
      }
      save_meal: {
        Args: { p_items: Json; p_meal_id: string; p_name: string }
        Returns: string
      }
      save_session_sets: {
        Args: { p_finished_at?: string; p_session_id: string; p_sets: Json }
        Returns: undefined
      }
      seed_full_body: {
        Args: { p_exercises: Json; p_name: string }
        Returns: boolean
      }
      seed_substances: {
        Args: { p_foods: Json; p_products: Json }
        Returns: boolean
      }
      seed_supplements: { Args: { p_products: Json }; Returns: boolean }
      set_routine_items: {
        Args: { p_items: Json; p_routine: string }
        Returns: undefined
      }
      set_routine_schedule: {
        Args: {
          p_every_days: number
          p_food_id: string
          p_id?: string
          p_product_id: string
          p_start_day: string
        }
        Returns: undefined
      }
      set_supplement_daily: { Args: { p_daily: boolean }; Returns: undefined }
      settle_night: {
        Args: {
          p_boundary: string
          p_end_at: string
          p_end_source: string
          p_id: string
        }
        Returns: undefined
      }
      sync_pk: { Args: { p_keys: string[]; p_row: Json }; Returns: Json }
      sync_pull: {
        Args: { p_after?: Json; p_limit?: number; p_since: number }
        Returns: Json
      }
      sync_track: { Args: { p_table: unknown }; Returns: undefined }
      sync_watermark: { Args: Record<PropertyKey, never>; Returns: number }
      update_food_entry: {
        Args: { p_entry_id: string; p_items: Json; p_name: string }
        Returns: undefined
      }
      write_food_entry_items: {
        Args: { p_entry_id: string; p_items: Json }
        Returns: undefined
      }
    }
    Enums: {
      [_ in never]: never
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
    Enums: {},
  },
} as const
