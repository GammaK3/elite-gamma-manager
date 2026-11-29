import type { Database as GeneratedDatabase } from "./database.types";

type Replace<T, TReplacement> = Omit<T, keyof TReplacement> & TReplacement;

type AddNullableArgs<
  TFunction extends { Args: object },
  TNullableKeys extends keyof TFunction["Args"]
> = Replace<TFunction, {
  Args: {
    [TKey in keyof TFunction["Args"]]: TKey extends TNullableKeys
      ? TFunction["Args"][TKey] | null
      : TFunction["Args"][TKey];
  };
}>;

type GeneratedFunctions = GeneratedDatabase["public"]["Functions"];
type GeneratedTables = GeneratedDatabase["public"]["Tables"];
type GeneratedViews = GeneratedDatabase["public"]["Views"];

type CostStatus = "pending_review" | "documented" | "verified";

type PurchaseItemRow = Replace<GeneratedTables["purchase_items"]["Row"], {
  cost_status: CostStatus;
}>;
type PurchaseItemInsert = Replace<GeneratedTables["purchase_items"]["Insert"], {
  cost_status?: CostStatus;
}>;
type PurchaseItemUpdate = Replace<GeneratedTables["purchase_items"]["Update"], {
  cost_status?: CostStatus;
}>;
type SaleItemRow = Replace<GeneratedTables["sale_items"]["Row"], {
  unit_cost_snapshot: number | null;
}>;
type SaleItemInsert = Replace<GeneratedTables["sale_items"]["Insert"], {
  unit_cost_snapshot: number | null;
}>;
type SaleItemUpdate = Replace<GeneratedTables["sale_items"]["Update"], {
  unit_cost_snapshot?: number | null;
}>;

type Tables = Replace<GeneratedTables, {
  sale_items: Replace<GeneratedTables["sale_items"], {
    Row: SaleItemRow;
    Insert: SaleItemInsert;
    Update: SaleItemUpdate;
  }>;
  purchase_items: Replace<GeneratedTables["purchase_items"], {
    Row: PurchaseItemRow;
    Insert: PurchaseItemInsert;
    Update: PurchaseItemUpdate;
  }>;
  inventory_cost_layers: {
    Row: {
      id: string;
      fifo_sequence: number;
      business_id: string;
      product_id: string;
      source_movement_id: string;
      origin_sale_item_id: string | null;
      origin_sale_layer_id: string | null;
      quantity_original: number;
      quantity_remaining: number;
      unit_cost_pen: number | null;
      cost_status: CostStatus;
      received_at: string;
      created_at: string;
    };
    Insert: {
      id?: string;
      business_id: string;
      product_id: string;
      source_movement_id: string;
      origin_sale_item_id?: string | null;
      origin_sale_layer_id?: string | null;
      quantity_original: number;
      quantity_remaining: number;
      unit_cost_pen?: number | null;
      cost_status: CostStatus;
      received_at: string;
      created_at?: string;
    };
    Update: {
      id?: string;
      business_id?: string;
      product_id?: string;
      source_movement_id?: string;
      origin_sale_item_id?: string | null;
      origin_sale_layer_id?: string | null;
      quantity_original?: number;
      quantity_remaining?: number;
      unit_cost_pen?: number | null;
      cost_status?: CostStatus;
      received_at?: string;
      created_at?: string;
    };
    Relationships: [];
  };
  inventory_cost_allocations: {
    Row: {
      id: string;
      business_id: string;
      product_id: string;
      stock_movement_id: string;
      inventory_cost_layer_id: string;
      sale_item_id: string | null;
      quantity: number;
      unit_cost_pen: number | null;
      cost_status: CostStatus;
      allocated_at: string;
    };
    Insert: {
      id?: string;
      business_id: string;
      product_id: string;
      stock_movement_id: string;
      inventory_cost_layer_id: string;
      sale_item_id?: string | null;
      quantity: number;
      unit_cost_pen?: number | null;
      cost_status: CostStatus;
      allocated_at?: string;
    };
    Update: {
      id?: string;
      business_id?: string;
      product_id?: string;
      stock_movement_id?: string;
      inventory_cost_layer_id?: string;
      sale_item_id?: string | null;
      quantity?: number;
      unit_cost_pen?: number | null;
      cost_status?: CostStatus;
      allocated_at?: string;
    };
    Relationships: [];
  };
  inventory_cost_layer_reviews: {
    Row: {
      id: string;
      business_id: string;
      inventory_cost_layer_id: string;
      reviewed_by: string;
      reviewed_at: string;
      previous_unit_cost_pen: number | null;
      new_unit_cost_pen: number;
      previous_cost_status: string;
      new_cost_status: "documented" | "verified";
      justification: string;
    };
    Insert: {
      id?: string;
      business_id: string;
      inventory_cost_layer_id: string;
      reviewed_by: string;
      reviewed_at?: string;
      previous_unit_cost_pen?: number | null;
      new_unit_cost_pen: number;
      previous_cost_status: string;
      new_cost_status: "documented" | "verified";
      justification: string;
    };
    Update: {
      id?: string;
      business_id?: string;
      inventory_cost_layer_id?: string;
      reviewed_by?: string;
      reviewed_at?: string;
      previous_unit_cost_pen?: number | null;
      new_unit_cost_pen?: number;
      previous_cost_status?: string;
      new_cost_status?: "documented" | "verified";
      justification?: string;
    };
    Relationships: [];
  };
  product_cost_reviews: {
    Row: {
      id: string;
      business_id: string;
      product_id: string;
      reviewed_by: string;
      reviewed_at: string;
      previous_cost_price: number;
      new_cost_price: number;
      previous_cost_status: "pending_review";
      new_cost_status: "documented";
      evidence_source: string;
      justification: string;
    };
    Insert: {
      id?: string;
      business_id: string;
      product_id: string;
      reviewed_by: string;
      reviewed_at?: string;
      previous_cost_price: number;
      new_cost_price: number;
      previous_cost_status: "pending_review";
      new_cost_status: "documented";
      evidence_source: string;
      justification: string;
    };
    Update: {
      id?: string;
      business_id?: string;
      product_id?: string;
      reviewed_by?: string;
      reviewed_at?: string;
      previous_cost_price?: number;
      new_cost_price?: number;
      previous_cost_status?: "pending_review";
      new_cost_status?: "documented";
      evidence_source?: string;
      justification?: string;
    };
    Relationships: [];
  };
}>;

type Views = Replace<GeneratedViews, {
  inventory_fifo_product_balances: {
    Row: {
      business_id: string;
      product_id: string;
      product_name: string;
      stock_quantity: number;
      layer_quantity: number;
      quantity_difference: number;
      valued_quantity: number;
      inventory_value_pen: number;
      pending_quantity: number;
      pending_candidate_value_pen: number | null;
      unknown_pending_quantity: number;
    };
    Relationships: [];
  };
  inventory_fifo_sale_costs: {
    Row: {
      business_id: string;
      sale_id: string;
      sale_status: string;
      payment_status: string;
      sale_date: string;
      payment_confirmed_at: string | null;
      sale_total_pen: number;
      sale_item_count: number;
      sold_quantity: number;
      allocated_quantity: number;
      pending_cost_quantity: number;
      all_costs_confirmed: boolean;
      cogs_pen: number | null;
      gross_profit_pen: number | null;
      gross_margin_percent: number | null;
    };
    Relationships: [];
  };
  inventory_fifo_return_cogs: {
    Row: {
      business_id: string;
      return_movement_id: string;
      product_id: string;
      return_date: string;
      return_reference: string | null;
      sale_item_id: string | null;
      sale_id: string | null;
      returned_quantity: number;
      cost_status: CostStatus | null;
      cost_confirmed: boolean;
      cogs_reduction_pen: number | null;
    };
    Relationships: [];
  };
}>;

type Functions = Replace<GeneratedFunctions, {
  create_expense_record: AddNullableArgs<
    GeneratedFunctions["create_expense_record"],
    "p_due_date" | "p_notes"
  >;
  create_product_catalog_item: AddNullableArgs<
    GeneratedFunctions["create_product_catalog_item"],
    "p_manufacturer_sku"
  >;
  create_purchase_draft: AddNullableArgs<
    GeneratedFunctions["create_purchase_draft"],
    "p_supplier_id" | "p_document_number" | "p_notes"
  >;
  create_sale_draft: AddNullableArgs<
    GeneratedFunctions["create_sale_draft"],
    "p_customer_id" | "p_notes"
  >;
  register_sale_payment: AddNullableArgs<
    GeneratedFunctions["register_sale_payment"],
    "p_reference"
  >;
  save_sale_delivery: AddNullableArgs<
    GeneratedFunctions["save_sale_delivery"],
    "p_address_reference" | "p_notes"
  >;
  set_inventory_count_item: AddNullableArgs<
    GeneratedFunctions["set_inventory_count_item"],
    "p_counted_quantity"
  >;
  update_purchase_draft_costs: AddNullableArgs<
    GeneratedFunctions["update_purchase_draft_costs"],
    "p_notes"
  >;
  update_sale_delivery_status: AddNullableArgs<
    GeneratedFunctions["update_sale_delivery_status"],
    "p_driver_reference" | "p_notes"
  >;
  add_purchase_item_with_cost_status: {
    Args: {
      p_business_id: string;
      p_purchase_id: string;
      p_product_id: string;
      p_quantity: number;
      p_original_unit_cost: number;
      p_cost_status: CostStatus;
    };
    Returns: string;
  };
  review_inventory_cost_layer: {
    Args: {
      p_business_id: string;
      p_layer_id: string;
      p_unit_cost_pen: number;
      p_cost_status: "documented" | "verified";
      p_justification: string;
    };
    Returns: undefined;
  };
  review_product_catalog_cost: {
    Args: {
      p_business_id: string;
      p_product_id: string;
      p_evidence_source: string;
      p_justification: string;
    };
    Returns: string;
  };
  register_sale_return: {
    Args: {
      p_business_id: string;
      p_sale_id: string;
      p_sale_item_id: string;
      p_product_id: string;
      p_quantity: number;
      p_idempotency_key: string;
    };
    Returns: string;
  };
}>;

export type Database = Replace<GeneratedDatabase, {
  public: Replace<GeneratedDatabase["public"], {
    Tables: Tables;
    Views: Views;
    Functions: Functions;
  }>;
}>;
