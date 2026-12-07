use spacey_core::cleaner::{CleanOptions, human_bytes, run_clean_with_options};

fn main() {
    let dry_run = std::env::args().any(|arg| arg == "--dry-run" || arg == "-n");
    let json = std::env::args().any(|arg| arg == "--json");
    let report = run_clean_with_options(CleanOptions { dry_run });
    if json {
        match serde_json::to_string_pretty(&report) {
            Ok(text) => println!("{text}"),
            Err(error) => eprintln!("could not encode the report: {error}"),
        }
        return;
    }

    println!("{}", report.summary());
    for category in &report.categories {
        println!(
            "- {}: {}, {} items",
            category.name,
            human_bytes(category.bytes),
            category.item_count
        );
    }

    if !report.warnings.is_empty() {
        println!("\nWarnings:");
        for warning in &report.warnings {
            println!("- {warning}");
        }
    }
}
