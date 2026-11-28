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
      accounts_receivable: {
        Row: {
          balance: number | null
          business_id: string
          collected_amount: number
          created_at: string
          description: string
          due_date: string | null
          id: string
          import_batch_id: string | null
          notes: string | null
          original_amount: number
          record_status: string
          reference_label: string | null
          source_date: string | null
          source_reference: string | null
        }
        Insert: {
          balance?: number | null
          business_id: string
          collected_amount?: number
          created_at?: string
          description: string
          due_date?: string | null
          id?: string
          import_batch_id?: string | null
          notes?: string | null
          original_amount: number
          record_status?: string
          reference_label?: string | null
          source_date?: string | null
          source_reference?: string | null
        }
        Update: {
          balance?: number | null
          business_id?: string
          collected_amount?: number
          created_at?: string
          description?: string
          due_date?: string | null
          id?: string
          import_batch_id?: string | null
          notes?: string | null
          original_amount?: number
          record_status?: string
          reference_label?: string | null
          source_date?: string | null
          source_reference?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "accounts_receivable_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "accounts_receivable_business_id_import_batch_id_fkey"
            columns: ["business_id", "import_batch_id"]
            isOneToOne: false
            referencedRelation: "data_import_batches"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      brands: {
        Row: {
          business_id: string
          created_at: string
          id: string
          name: string
          updated_at: string
        }
        Insert: {
          business_id: string
          created_at?: string
          id?: string
          name: string
          updated_at?: string
        }
        Update: {
          business_id?: string
          created_at?: string
          id?: string
          name?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "brands_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      business_settings: {
        Row: {
          business_id: string
          created_at: string
          currency_code: string
          delivery_cost_paid_by: string
          delivery_payment_policy: string
          opened_at: string
          source_cutoff_date: string | null
          timezone: string
          updated_at: string
        }
        Insert: {
          business_id: string
          created_at?: string
          currency_code?: string
          delivery_cost_paid_by?: string
          delivery_payment_policy?: string
          opened_at?: string
          source_cutoff_date?: string | null
          timezone?: string
          updated_at?: string
        }
        Update: {
          business_id?: string
          created_at?: string
          currency_code?: string
          delivery_cost_paid_by?: string
          delivery_payment_policy?: string
          opened_at?: string
          source_cutoff_date?: string | null
          timezone?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "business_settings_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: true
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      businesses: {
        Row: {
          address: string | null
          contact_email: string | null
          contact_phone: string | null
          created_at: string
          currency_code: string
          id: string
          legal_name: string | null
          name: string
          owner_id: string
          tax_id: string | null
          updated_at: string
        }
        Insert: {
          address?: string | null
          contact_email?: string | null
          contact_phone?: string | null
          created_at?: string
          currency_code?: string
          id?: string
          legal_name?: string | null
          name: string
          owner_id: string
          tax_id?: string | null
          updated_at?: string
        }
        Update: {
          address?: string | null
          contact_email?: string | null
          contact_phone?: string | null
          created_at?: string
          currency_code?: string
          id?: string
          legal_name?: string | null
          name?: string
          owner_id?: string
          tax_id?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      cash_accounts: {
        Row: {
          account_type: string
          business_id: string
          created_at: string
          currency_code: string
          id: string
          is_active: boolean
          name: string
        }
        Insert: {
          account_type?: string
          business_id: string
          created_at?: string
          currency_code?: string
          id?: string
          is_active?: boolean
          name: string
        }
        Update: {
          account_type?: string
          business_id?: string
          created_at?: string
          currency_code?: string
          id?: string
          is_active?: boolean
          name?: string
        }
        Relationships: [
          {
            foreignKeyName: "cash_accounts_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      cash_movements: {
        Row: {
          amount: number
          business_id: string
          cash_account_id: string
          created_at: string
          created_by: string | null
          direction: string
          effective_at: string
          external_reference: string | null
          id: string
          import_batch_id: string | null
          movement_type: string
          notes: string | null
          payment_method: string | null
          source_date: string | null
        }
        Insert: {
          amount: number
          business_id: string
          cash_account_id: string
          created_at?: string
          created_by?: string | null
          direction: string
          effective_at?: string
          external_reference?: string | null
          id?: string
          import_batch_id?: string | null
          movement_type: string
          notes?: string | null
          payment_method?: string | null
          source_date?: string | null
        }
        Update: {
          amount?: number
          business_id?: string
          cash_account_id?: string
          created_at?: string
          created_by?: string | null
          direction?: string
          effective_at?: string
          external_reference?: string | null
          id?: string
          import_batch_id?: string | null
          movement_type?: string
          notes?: string | null
          payment_method?: string | null
          source_date?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "cash_movements_business_id_cash_account_id_fkey"
            columns: ["business_id", "cash_account_id"]
            isOneToOne: false
            referencedRelation: "cash_account_balances"
            referencedColumns: ["business_id", "cash_account_id"]
          },
          {
            foreignKeyName: "cash_movements_business_id_cash_account_id_fkey"
            columns: ["business_id", "cash_account_id"]
            isOneToOne: false
            referencedRelation: "cash_accounts"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "cash_movements_business_id_import_batch_id_fkey"
            columns: ["business_id", "import_batch_id"]
            isOneToOne: false
            referencedRelation: "data_import_batches"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      categories: {
        Row: {
          business_id: string
          created_at: string
          description: string | null
          id: string
          name: string
          updated_at: string
        }
        Insert: {
          business_id: string
          created_at?: string
          description?: string | null
          id?: string
          name: string
          updated_at?: string
        }
        Update: {
          business_id?: string
          created_at?: string
          description?: string | null
          id?: string
          name?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "categories_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      customers: {
        Row: {
          address: string | null
          business_id: string
          created_at: string
          district: string | null
          email: string | null
          full_name: string
          id: string
          notes: string | null
          phone: string | null
          updated_at: string
        }
        Insert: {
          address?: string | null
          business_id: string
          created_at?: string
          district?: string | null
          email?: string | null
          full_name: string
          id?: string
          notes?: string | null
          phone?: string | null
          updated_at?: string
        }
        Update: {
          address?: string | null
          business_id?: string
          created_at?: string
          district?: string | null
          email?: string | null
          full_name?: string
          id?: string
          notes?: string | null
          phone?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "customers_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      data_import_batches: {
        Row: {
          business_id: string
          id: string
          imported_at: string
          notes: string | null
          source_cutoff_date: string | null
          source_file_name: string
          source_key: string
          status: string
          system_opened_at: string
        }
        Insert: {
          business_id: string
          id?: string
          imported_at?: string
          notes?: string | null
          source_cutoff_date?: string | null
          source_file_name: string
          source_key: string
          status?: string
          system_opened_at: string
        }
        Update: {
          business_id?: string
          id?: string
          imported_at?: string
          notes?: string | null
          source_cutoff_date?: string | null
          source_file_name?: string
          source_key?: string
          status?: string
          system_opened_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "data_import_batches_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      deliveries: {
        Row: {
          address_reference: string | null
          business_id: string
          confirmation_code_received_at: string | null
          created_at: string
          delivered_at: string | null
          delivery_address: string | null
          delivery_cost: number
          delivery_paid_by: string
          delivery_status: string
          driver_reference: string | null
          id: string
          notes: string | null
          provider: string
          recipient_name: string | null
          recipient_phone: string | null
          sale_id: string
        }
        Insert: {
          address_reference?: string | null
          business_id: string
          confirmation_code_received_at?: string | null
          created_at?: string
          delivered_at?: string | null
          delivery_address?: string | null
          delivery_cost?: number
          delivery_paid_by?: string
          delivery_status?: string
          driver_reference?: string | null
          id?: string
          notes?: string | null
          provider?: string
          recipient_name?: string | null
          recipient_phone?: string | null
          sale_id: string
        }
        Update: {
          address_reference?: string | null
          business_id?: string
          confirmation_code_received_at?: string | null
          created_at?: string
          delivered_at?: string | null
          delivery_address?: string | null
          delivery_cost?: number
          delivery_paid_by?: string
          delivery_status?: string
          driver_reference?: string | null
          id?: string
          notes?: string | null
          provider?: string
          recipient_name?: string | null
          recipient_phone?: string | null
          sale_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "deliveries_business_id_sale_id_fkey"
            columns: ["business_id", "sale_id"]
            isOneToOne: false
            referencedRelation: "sales"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      expenses: {
        Row: {
          amount: number
          business_id: string
          category: string
          created_at: string
          description: string
          due_date: string | null
          expense_date: string
          id: string
          import_batch_id: string | null
          notes: string | null
          paid_at: string | null
          payment_method: string | null
          payment_status: string
          record_status: string
          recurring_schedule_id: string | null
          source_reference: string | null
        }
        Insert: {
          amount: number
          business_id: string
          category: string
          created_at?: string
          description: string
          due_date?: string | null
          expense_date: string
          id?: string
          import_batch_id?: string | null
          notes?: string | null
          paid_at?: string | null
          payment_method?: string | null
          payment_status?: string
          record_status?: string
          recurring_schedule_id?: string | null
          source_reference?: string | null
        }
        Update: {
          amount?: number
          business_id?: string
          category?: string
          created_at?: string
          description?: string
          due_date?: string | null
          expense_date?: string
          id?: string
          import_batch_id?: string | null
          notes?: string | null
          paid_at?: string | null
          payment_method?: string | null
          payment_status?: string
          record_status?: string
          recurring_schedule_id?: string | null
          source_reference?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "expenses_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "expenses_business_id_import_batch_id_fkey"
            columns: ["business_id", "import_batch_id"]
            isOneToOne: false
            referencedRelation: "data_import_batches"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "expenses_business_id_recurring_schedule_id_fkey"
            columns: ["business_id", "recurring_schedule_id"]
            isOneToOne: false
            referencedRelation: "recurring_expense_schedules"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      inventory_count_items: {
        Row: {
          business_id: string
          counted_quantity: number | null
          created_at: string
          id: string
          inventory_count_id: string
          notes: string | null
          product_id: string
          system_quantity: number
        }
        Insert: {
          business_id: string
          counted_quantity?: number | null
          created_at?: string
          id?: string
          inventory_count_id: string
          notes?: string | null
          product_id: string
          system_quantity: number
        }
        Update: {
          business_id?: string
          counted_quantity?: number | null
          created_at?: string
          id?: string
          inventory_count_id?: string
          notes?: string | null
          product_id?: string
          system_quantity?: number
        }
        Relationships: [
          {
            foreignKeyName: "inventory_count_items_business_id_inventory_count_id_fkey"
            columns: ["business_id", "inventory_count_id"]
            isOneToOne: false
            referencedRelation: "inventory_counts"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "inventory_count_items_business_id_product_id_fkey"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "product_stock"
            referencedColumns: ["business_id", "product_id"]
          },
          {
            foreignKeyName: "inventory_count_items_business_id_product_id_fkey"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      inventory_counts: {
        Row: {
          business_id: string
          completed_at: string | null
          completed_by: string | null
          count_date: string
          created_at: string
          created_by: string | null
          id: string
          notes: string | null
          status: string
        }
        Insert: {
          business_id: string
          completed_at?: string | null
          completed_by?: string | null
          count_date?: string
          created_at?: string
          created_by?: string | null
          id?: string
          notes?: string | null
          status?: string
        }
        Update: {
          business_id?: string
          completed_at?: string | null
          completed_by?: string | null
          count_date?: string
          created_at?: string
          created_by?: string | null
          id?: string
          notes?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "inventory_counts_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      inventory_discrepancies: {
        Row: {
          business_id: string
          created_at: string
          difference: number | null
          explanation: string | null
          id: string
          import_batch_id: string | null
          notes: string | null
          physical_stock_confirmed: number
          product_id: string
          source_reference: string
          source_stock_initial: number
          status: string
        }
        Insert: {
          business_id: string
          created_at?: string
          difference?: number | null
          explanation?: string | null
          id?: string
          import_batch_id?: string | null
          notes?: string | null
          physical_stock_confirmed: number
          product_id: string
          source_reference: string
          source_stock_initial: number
          status?: string
        }
        Update: {
          business_id?: string
          created_at?: string
          difference?: number | null
          explanation?: string | null
          id?: string
          import_batch_id?: string | null
          notes?: string | null
          physical_stock_confirmed?: number
          product_id?: string
          source_reference?: string
          source_stock_initial?: number
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "inventory_discrepancies_business_id_import_batch_id_fkey"
            columns: ["business_id", "import_batch_id"]
            isOneToOne: false
            referencedRelation: "data_import_batches"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "inventory_discrepancies_business_id_product_id_fkey"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "product_stock"
            referencedColumns: ["business_id", "product_id"]
          },
          {
            foreignKeyName: "inventory_discrepancies_business_id_product_id_fkey"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      payments: {
        Row: {
          amount: number
          business_id: string
          cash_account_id: string | null
          created_at: string
          id: string
          payment_method: string
          payment_status: string
          received_at: string | null
          reference: string | null
          sale_id: string
          verified_by: string | null
        }
        Insert: {
          amount: number
          business_id: string
          cash_account_id?: string | null
          created_at?: string
          id?: string
          payment_method: string
          payment_status?: string
          received_at?: string | null
          reference?: string | null
          sale_id: string
          verified_by?: string | null
        }
        Update: {
          amount?: number
          business_id?: string
          cash_account_id?: string | null
          created_at?: string
          id?: string
          payment_method?: string
          payment_status?: string
          received_at?: string | null
          reference?: string | null
          sale_id?: string
          verified_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "payments_business_id_sale_id_fkey"
            columns: ["business_id", "sale_id"]
            isOneToOne: false
            referencedRelation: "sales"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "payments_cash_account_business_fk"
            columns: ["business_id", "cash_account_id"]
            isOneToOne: false
            referencedRelation: "cash_account_balances"
            referencedColumns: ["business_id", "cash_account_id"]
          },
          {
            foreignKeyName: "payments_cash_account_business_fk"
            columns: ["business_id", "cash_account_id"]
            isOneToOne: false
            referencedRelation: "cash_accounts"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      product_price_snapshots: {
        Row: {
          business_id: string
          competitor_range: string | null
          created_at: string
          id: string
          import_batch_id: string | null
          minimum_margin: number | null
          product_id: string
          publication_price: number | null
          reviewed_on: string
          source_gross_margin: number | null
          source_gross_profit: number | null
          source_minimum_price: number | null
          source_row: number | null
          source_sheet: string
          strategy: string | null
          target_price: number | null
        }
        Insert: {
          business_id: string
          competitor_range?: string | null
          created_at?: string
          id?: string
          import_batch_id?: string | null
          minimum_margin?: number | null
          product_id: string
          publication_price?: number | null
          reviewed_on: string
          source_gross_margin?: number | null
          source_gross_profit?: number | null
          source_minimum_price?: number | null
          source_row?: number | null
          source_sheet?: string
          strategy?: string | null
          target_price?: number | null
        }
        Update: {
          business_id?: string
          competitor_range?: string | null
          created_at?: string
          id?: string
          import_batch_id?: string | null
          minimum_margin?: number | null
          product_id?: string
          publication_price?: number | null
          reviewed_on?: string
          source_gross_margin?: number | null
          source_gross_profit?: number | null
          source_minimum_price?: number | null
          source_row?: number | null
          source_sheet?: string
          strategy?: string | null
          target_price?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "product_price_snapshots_business_id_import_batch_id_fkey"
            columns: ["business_id", "import_batch_id"]
            isOneToOne: false
            referencedRelation: "data_import_batches"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "product_price_snapshots_business_id_product_id_fkey"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "product_stock"
            referencedColumns: ["business_id", "product_id"]
          },
          {
            foreignKeyName: "product_price_snapshots_business_id_product_id_fkey"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      products: {
        Row: {
          brand_id: string | null
          business_id: string
          category_id: string | null
          color: string | null
          condition_status: string
          cost_price: number
          cost_source_note: string | null
          cost_status: string
          count_date_note: string | null
          created_at: string
          description: string | null
          fx_rate: number | null
          id: string
          import_batch_id: string | null
          inventory_status: string
          is_active: boolean
          last_counted_at: string | null
          manufacturer_sku: string | null
          min_sale_price: number | null
          minimum_stock: number
          model_name: string | null
          name: string
          offer_price: number | null
          original_currency_code: string | null
          original_unit_cost: number | null
          physical_stock_at_opening: number | null
          sale_price: number
          sku: string | null
          source_stock_initial: number | null
          technical_specs: Json
          updated_at: string
        }
        Insert: {
          brand_id?: string | null
          business_id: string
          category_id?: string | null
          color?: string | null
          condition_status?: string
          cost_price?: number
          cost_source_note?: string | null
          cost_status?: string
          count_date_note?: string | null
          created_at?: string
          description?: string | null
          fx_rate?: number | null
          id?: string
          import_batch_id?: string | null
          inventory_status?: string
          is_active?: boolean
          last_counted_at?: string | null
          manufacturer_sku?: string | null
          min_sale_price?: number | null
          minimum_stock?: number
          model_name?: string | null
          name: string
          offer_price?: number | null
          original_currency_code?: string | null
          original_unit_cost?: number | null
          physical_stock_at_opening?: number | null
          sale_price?: number
          sku?: string | null
          source_stock_initial?: number | null
          technical_specs?: Json
          updated_at?: string
        }
        Update: {
          brand_id?: string | null
          business_id?: string
          category_id?: string | null
          color?: string | null
          condition_status?: string
          cost_price?: number
          cost_source_note?: string | null
          cost_status?: string
          count_date_note?: string | null
          created_at?: string
          description?: string | null
          fx_rate?: number | null
          id?: string
          import_batch_id?: string | null
          inventory_status?: string
          is_active?: boolean
          last_counted_at?: string | null
          manufacturer_sku?: string | null
          min_sale_price?: number | null
          minimum_stock?: number
          model_name?: string | null
          name?: string
          offer_price?: number | null
          original_currency_code?: string | null
          original_unit_cost?: number | null
          physical_stock_at_opening?: number | null
          sale_price?: number
          sku?: string | null
          source_stock_initial?: number | null
          technical_specs?: Json
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "products_brand_fk"
            columns: ["business_id", "brand_id"]
            isOneToOne: false
            referencedRelation: "brands"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "products_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_category_fk"
            columns: ["business_id", "category_id"]
            isOneToOne: false
            referencedRelation: "categories"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "products_import_batch_fk"
            columns: ["business_id", "import_batch_id"]
            isOneToOne: false
            referencedRelation: "data_import_batches"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      purchase_expenses: {
        Row: {
          amount_pen: number
          business_id: string
          created_at: string
          description: string | null
          expense_type: string
          id: string
          purchase_id: string
        }
        Insert: {
          amount_pen: number
          business_id: string
          created_at?: string
          description?: string | null
          expense_type: string
          id?: string
          purchase_id: string
        }
        Update: {
          amount_pen?: number
          business_id?: string
          created_at?: string
          description?: string | null
          expense_type?: string
          id?: string
          purchase_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "purchase_expenses_purchase_fk"
            columns: ["business_id", "purchase_id"]
            isOneToOne: false
            referencedRelation: "purchases"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      purchase_items: {
        Row: {
          business_id: string
          created_at: string
          exchange_rate: number | null
          id: string
          landed_unit_cost_pen: number | null
          line_total: number | null
          original_currency_code: string | null
          original_unit_cost: number | null
          product_id: string
          purchase_id: string
          quantity: number
          unit_cost: number
        }
        Insert: {
          business_id: string
          created_at?: string
          exchange_rate?: number | null
          id?: string
          landed_unit_cost_pen?: number | null
          line_total?: number | null
          original_currency_code?: string | null
          original_unit_cost?: number | null
          product_id: string
          purchase_id: string
          quantity: number
          unit_cost: number
        }
        Update: {
          business_id?: string
          created_at?: string
          exchange_rate?: number | null
          id?: string
          landed_unit_cost_pen?: number | null
          line_total?: number | null
          original_currency_code?: string | null
          original_unit_cost?: number | null
          product_id?: string
          purchase_id?: string
          quantity?: number
          unit_cost?: number
        }
        Relationships: [
          {
            foreignKeyName: "purchase_items_product_fk"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "product_stock"
            referencedColumns: ["business_id", "product_id"]
          },
          {
            foreignKeyName: "purchase_items_product_fk"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "purchase_items_purchase_fk"
            columns: ["business_id", "purchase_id"]
            isOneToOne: false
            referencedRelation: "purchase_financial_summary"
            referencedColumns: ["business_id", "purchase_id"]
          },
          {
            foreignKeyName: "purchase_items_purchase_fk"
            columns: ["business_id", "purchase_id"]
            isOneToOne: false
            referencedRelation: "purchase_totals"
            referencedColumns: ["business_id", "purchase_id"]
          },
          {
            foreignKeyName: "purchase_items_purchase_fk"
            columns: ["business_id", "purchase_id"]
            isOneToOne: false
            referencedRelation: "purchases"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      purchases: {
        Row: {
          allocated_other_costs_pen: number | null
          allocated_shipping_pen: number | null
          business_id: string
          created_at: string
          created_by: string | null
          document_number: string | null
          exchange_rate: number | null
          exchange_rate_date: string | null
          id: string
          landed_total_pen: number | null
          notes: string | null
          original_currency_code: string | null
          original_subtotal: number | null
          other_costs: number
          other_costs_pen: number
          purchase_date: string
          shipping_cost: number
          shipping_cost_pen: number
          status: string
          supplier_id: string | null
          updated_at: string
        }
        Insert: {
          allocated_other_costs_pen?: number | null
          allocated_shipping_pen?: number | null
          business_id: string
          created_at?: string
          created_by?: string | null
          document_number?: string | null
          exchange_rate?: number | null
          exchange_rate_date?: string | null
          id?: string
          landed_total_pen?: number | null
          notes?: string | null
          original_currency_code?: string | null
          original_subtotal?: number | null
          other_costs?: number
          other_costs_pen?: number
          purchase_date?: string
          shipping_cost?: number
          shipping_cost_pen?: number
          status?: string
          supplier_id?: string | null
          updated_at?: string
        }
        Update: {
          allocated_other_costs_pen?: number | null
          allocated_shipping_pen?: number | null
          business_id?: string
          created_at?: string
          created_by?: string | null
          document_number?: string | null
          exchange_rate?: number | null
          exchange_rate_date?: string | null
          id?: string
          landed_total_pen?: number | null
          notes?: string | null
          original_currency_code?: string | null
          original_subtotal?: number | null
          other_costs?: number
          other_costs_pen?: number
          purchase_date?: string
          shipping_cost?: number
          shipping_cost_pen?: number
          status?: string
          supplier_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "purchases_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "purchases_supplier_fk"
            columns: ["business_id", "supplier_id"]
            isOneToOne: false
            referencedRelation: "suppliers"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      recurring_expense_schedules: {
        Row: {
          amount: number
          business_id: string
          category: string
          created_at: string
          currency_code: string
          description: string
          frequency_months: number
          id: string
          is_active: boolean
          next_due_date: string
          schedule_code: string
          start_date: string
          updated_at: string
        }
        Insert: {
          amount: number
          business_id: string
          category: string
          created_at?: string
          currency_code?: string
          description: string
          frequency_months?: number
          id?: string
          is_active?: boolean
          next_due_date: string
          schedule_code: string
          start_date: string
          updated_at?: string
        }
        Update: {
          amount?: number
          business_id?: string
          category?: string
          created_at?: string
          currency_code?: string
          description?: string
          frequency_months?: number
          id?: string
          is_active?: boolean
          next_due_date?: string
          schedule_code?: string
          start_date?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "recurring_expense_schedules_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      sale_items: {
        Row: {
          business_id: string
          cost_status_snapshot: string | null
          created_at: string
          discount_amount: number
          id: string
          min_sale_price_snapshot: number | null
          product_id: string
          product_name_snapshot: string | null
          quantity: number
          sale_id: string
          sku_snapshot: string | null
          unit_cost_snapshot: number
          unit_price: number
        }
        Insert: {
          business_id: string
          cost_status_snapshot?: string | null
          created_at?: string
          discount_amount?: number
          id?: string
          min_sale_price_snapshot?: number | null
          product_id: string
          product_name_snapshot?: string | null
          quantity: number
          sale_id: string
          sku_snapshot?: string | null
          unit_cost_snapshot: number
          unit_price: number
        }
        Update: {
          business_id?: string
          cost_status_snapshot?: string | null
          created_at?: string
          discount_amount?: number
          id?: string
          min_sale_price_snapshot?: number | null
          product_id?: string
          product_name_snapshot?: string | null
          quantity?: number
          sale_id?: string
          sku_snapshot?: string | null
          unit_cost_snapshot?: number
          unit_price?: number
        }
        Relationships: [
          {
            foreignKeyName: "sale_items_business_id_product_id_fkey"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "product_stock"
            referencedColumns: ["business_id", "product_id"]
          },
          {
            foreignKeyName: "sale_items_business_id_product_id_fkey"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "sale_items_business_id_sale_id_fkey"
            columns: ["business_id", "sale_id"]
            isOneToOne: false
            referencedRelation: "sales"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      sale_number_counters: {
        Row: {
          business_id: string
          last_number: number
          period_key: string
        }
        Insert: {
          business_id: string
          last_number?: number
          period_key: string
        }
        Update: {
          business_id?: string
          last_number?: number
          period_key?: string
        }
        Relationships: [
          {
            foreignKeyName: "sale_number_counters_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      sales: {
        Row: {
          business_id: string
          channel: string
          created_at: string
          created_by: string | null
          customer_id: string | null
          discount_amount: number
          id: string
          import_batch_id: string | null
          notes: string | null
          payment_confirmed_at: string | null
          payment_status: string
          product_subtotal: number
          sale_date: string
          sale_number: string | null
          source_reference: string | null
          status: string
          total_amount: number
          updated_at: string
        }
        Insert: {
          business_id: string
          channel?: string
          created_at?: string
          created_by?: string | null
          customer_id?: string | null
          discount_amount?: number
          id?: string
          import_batch_id?: string | null
          notes?: string | null
          payment_confirmed_at?: string | null
          payment_status?: string
          product_subtotal?: number
          sale_date?: string
          sale_number?: string | null
          source_reference?: string | null
          status?: string
          total_amount?: number
          updated_at?: string
        }
        Update: {
          business_id?: string
          channel?: string
          created_at?: string
          created_by?: string | null
          customer_id?: string | null
          discount_amount?: number
          id?: string
          import_batch_id?: string | null
          notes?: string | null
          payment_confirmed_at?: string | null
          payment_status?: string
          product_subtotal?: number
          sale_date?: string
          sale_number?: string | null
          source_reference?: string | null
          status?: string
          total_amount?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "sales_business_id_customer_id_fkey"
            columns: ["business_id", "customer_id"]
            isOneToOne: false
            referencedRelation: "customers"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "sales_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      stock_movements: {
        Row: {
          business_id: string
          created_at: string
          created_by: string | null
          id: string
          import_batch_id: string | null
          movement_type: string
          notes: string | null
          product_id: string
          purchase_id: string | null
          purchase_item_id: string | null
          quantity_delta: number
          source_date: string | null
          source_reference: string | null
          unit_cost: number | null
        }
        Insert: {
          business_id: string
          created_at?: string
          created_by?: string | null
          id?: string
          import_batch_id?: string | null
          movement_type: string
          notes?: string | null
          product_id: string
          purchase_id?: string | null
          purchase_item_id?: string | null
          quantity_delta: number
          source_date?: string | null
          source_reference?: string | null
          unit_cost?: number | null
        }
        Update: {
          business_id?: string
          created_at?: string
          created_by?: string | null
          id?: string
          import_batch_id?: string | null
          movement_type?: string
          notes?: string | null
          product_id?: string
          purchase_id?: string | null
          purchase_item_id?: string | null
          quantity_delta?: number
          source_date?: string | null
          source_reference?: string | null
          unit_cost?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "movements_product_fk"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "product_stock"
            referencedColumns: ["business_id", "product_id"]
          },
          {
            foreignKeyName: "movements_product_fk"
            columns: ["business_id", "product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "movements_purchase_fk"
            columns: ["business_id", "purchase_id"]
            isOneToOne: false
            referencedRelation: "purchase_financial_summary"
            referencedColumns: ["business_id", "purchase_id"]
          },
          {
            foreignKeyName: "movements_purchase_fk"
            columns: ["business_id", "purchase_id"]
            isOneToOne: false
            referencedRelation: "purchase_totals"
            referencedColumns: ["business_id", "purchase_id"]
          },
          {
            foreignKeyName: "movements_purchase_fk"
            columns: ["business_id", "purchase_id"]
            isOneToOne: false
            referencedRelation: "purchases"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "movements_purchase_item_fk"
            columns: ["business_id", "purchase_item_id"]
            isOneToOne: true
            referencedRelation: "purchase_items"
            referencedColumns: ["business_id", "id"]
          },
          {
            foreignKeyName: "stock_movements_import_batch_fk"
            columns: ["business_id", "import_batch_id"]
            isOneToOne: false
            referencedRelation: "data_import_batches"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      suppliers: {
        Row: {
          address: string | null
          business_id: string
          contact_name: string | null
          created_at: string
          email: string | null
          id: string
          is_active: boolean
          name: string
          notes: string | null
          phone: string | null
          updated_at: string
        }
        Insert: {
          address?: string | null
          business_id: string
          contact_name?: string | null
          created_at?: string
          email?: string | null
          id?: string
          is_active?: boolean
          name: string
          notes?: string | null
          phone?: string | null
          updated_at?: string
        }
        Update: {
          address?: string | null
          business_id?: string
          contact_name?: string | null
          created_at?: string
          email?: string | null
          id?: string
          is_active?: boolean
          name?: string
          notes?: string | null
          phone?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "suppliers_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Views: {
      cash_account_balances: {
        Row: {
          balance: number | null
          business_id: string | null
          cash_account_id: string | null
          cash_account_name: string | null
          currency_code: string | null
          is_active: boolean | null
          movement_count: number | null
        }
        Relationships: [
          {
            foreignKeyName: "cash_accounts_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      product_stock: {
        Row: {
          business_id: string | null
          cost_status: string | null
          inventory_status: string | null
          last_counted_at: string | null
          minimum_stock: number | null
          name: string | null
          product_id: string | null
          sku: string | null
          stock_quantity: number | null
        }
        Relationships: [
          {
            foreignKeyName: "products_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
      purchase_financial_summary: {
        Row: {
          allocated_other_costs_pen: number | null
          allocated_shipping_pen: number | null
          business_id: string | null
          document_number: string | null
          exchange_rate: number | null
          exchange_rate_date: string | null
          item_count: number | null
          landed_total_difference_pen: number | null
          landed_total_pen: number | null
          line_subtotal_original: number | null
          lines_landed_total_pen: number | null
          lines_missing_landed_cost: number | null
          original_currency_code: string | null
          original_subtotal: number | null
          other_costs: number | null
          other_costs_pen: number | null
          purchase_date: string | null
          purchase_id: string | null
          shipping_cost: number | null
          shipping_cost_pen: number | null
          status: string | null
          supplier_id: string | null
        }
        Relationships: [
          {
            foreignKeyName: "purchases_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "purchases_supplier_fk"
            columns: ["business_id", "supplier_id"]
            isOneToOne: false
            referencedRelation: "suppliers"
            referencedColumns: ["business_id", "id"]
          },
        ]
      }
      purchase_totals: {
        Row: {
          business_id: string | null
          other_costs: number | null
          purchase_id: string | null
          shipping_cost: number | null
          status: string | null
          subtotal: number | null
          total_amount: number | null
        }
        Relationships: [
          {
            foreignKeyName: "purchases_business_id_fkey"
            columns: ["business_id"]
            isOneToOne: false
            referencedRelation: "businesses"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Functions: {
      add_purchase_item: {
        Args: {
          p_business_id: string
          p_original_unit_cost: number
          p_product_id: string
          p_purchase_id: string
          p_quantity: number
        }
        Returns: string
      }
      add_sale_item: {
        Args: {
          p_business_id: string
          p_product_id: string
          p_quantity: number
          p_sale_id: string
          p_unit_price: number
        }
        Returns: string
      }
      cancel_expense_record: {
        Args: { p_business_id: string; p_expense_id: string; p_reason: string }
        Returns: undefined
      }
      cancel_inventory_count: {
        Args: { p_business_id: string; p_count_id: string }
        Returns: undefined
      }
      cancel_purchase_draft: {
        Args: { p_business_id: string; p_purchase_id: string }
        Returns: undefined
      }
      cancel_sale_draft: {
        Args: { p_business_id: string; p_sale_id: string }
        Returns: undefined
      }
      complete_inventory_count: {
        Args: { p_business_id: string; p_count_id: string }
        Returns: undefined
      }
      confirm_expense_payment: {
        Args: {
          p_business_id: string
          p_cash_account_id: string
          p_expense_id: string
          p_payment_method: string
        }
        Returns: string
      }
      confirm_sale_delivery: {
        Args: { p_business_id: string; p_delivery_id: string }
        Returns: undefined
      }
      confirm_sale_payment: {
        Args: {
          p_business_id: string
          p_cash_account_id: string
          p_payment_id: string
        }
        Returns: undefined
      }
      create_expense_record: {
        Args: {
          p_amount: number
          p_business_id: string
          p_category: string
          p_description: string
          p_due_date: string
          p_expense_date: string
          p_notes: string
        }
        Returns: string
      }
      create_product_catalog_item: {
        Args: {
          p_brand_id?: string
          p_business_id: string
          p_category_id?: string
          p_color?: string
          p_condition_status?: string
          p_cost_price?: number
          p_description?: string
          p_manufacturer_sku?: string
          p_min_sale_price?: number
          p_minimum_stock?: number
          p_model_name?: string
          p_name: string
          p_offer_price?: number
          p_sale_price?: number
          p_sku?: string
        }
        Returns: string
      }
      create_product_with_stock: {
        Args: {
          p_brand_id?: string
          p_business_id: string
          p_category_id?: string
          p_cost_price?: number
          p_description?: string
          p_initial_stock?: number
          p_min_sale_price?: number
          p_minimum_stock?: number
          p_name: string
          p_offer_price?: number
          p_sale_price?: number
          p_sku?: string
        }
        Returns: string
      }
      create_purchase_draft: {
        Args: {
          p_business_id: string
          p_document_number: string
          p_exchange_rate: number
          p_exchange_rate_date: string
          p_notes: string
          p_original_currency_code: string
          p_other_costs: number
          p_purchase_date: string
          p_shipping_cost: number
          p_supplier_id: string
        }
        Returns: string
      }
      create_recurring_expense_schedule: {
        Args: {
          p_amount: number
          p_business_id: string
          p_category: string
          p_description: string
          p_frequency_months: number
          p_schedule_code: string
          p_start_date: string
        }
        Returns: string
      }
      create_sale_draft: {
        Args: {
          p_business_id: string
          p_channel: string
          p_customer_id: string
          p_notes: string
        }
        Returns: string
      }
      delete_or_archive_product: {
        Args: { p_business_id: string; p_product_id: string }
        Returns: string
      }
      generate_due_recurring_expenses: {
        Args: { p_business_id: string }
        Returns: number
      }
      mark_sale_preparing: {
        Args: { p_business_id: string; p_sale_id: string }
        Returns: undefined
      }
      owns_business: { Args: { target_business_id: string }; Returns: boolean }
      receive_purchase: {
        Args: { p_business_id: string; p_purchase_id: string }
        Returns: undefined
      }
      register_sale_payment: {
        Args: {
          p_amount: number
          p_business_id: string
          p_payment_method: string
          p_reference: string
          p_sale_id: string
        }
        Returns: string
      }
      remove_purchase_item: {
        Args: { p_business_id: string; p_purchase_item_id: string }
        Returns: undefined
      }
      remove_sale_item: {
        Args: { p_business_id: string; p_sale_item_id: string }
        Returns: undefined
      }
      restore_product_catalog_item: {
        Args: { p_business_id: string; p_product_id: string }
        Returns: undefined
      }
      save_sale_delivery: {
        Args: {
          p_address_reference: string
          p_business_id: string
          p_delivery_address: string
          p_delivery_cost: number
          p_notes: string
          p_recipient_name: string
          p_recipient_phone: string
          p_sale_id: string
        }
        Returns: string
      }
      set_inventory_count_item: {
        Args: {
          p_business_id: string
          p_count_id: string
          p_counted_quantity: number
          p_notes?: string
          p_product_id: string
        }
        Returns: undefined
      }
      set_recurring_expense_schedule_active: {
        Args: {
          p_business_id: string
          p_is_active: boolean
          p_schedule_id: string
        }
        Returns: undefined
      }
      set_sale_discount: {
        Args: {
          p_business_id: string
          p_discount_amount: number
          p_sale_id: string
        }
        Returns: undefined
      }
      start_inventory_count: {
        Args: { p_business_id: string; p_notes?: string }
        Returns: string
      }
      submit_sale_for_payment: {
        Args: { p_business_id: string; p_sale_id: string }
        Returns: undefined
      }
      update_purchase_draft_costs: {
        Args: {
          p_business_id: string
          p_notes: string
          p_other_costs: number
          p_purchase_id: string
          p_shipping_cost: number
        }
        Returns: undefined
      }
      update_purchase_item: {
        Args: {
          p_business_id: string
          p_original_unit_cost: number
          p_purchase_item_id: string
          p_quantity: number
        }
        Returns: undefined
      }
      update_sale_delivery_status: {
        Args: {
          p_business_id: string
          p_delivery_id: string
          p_delivery_status: string
          p_driver_reference: string
          p_notes: string
        }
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
