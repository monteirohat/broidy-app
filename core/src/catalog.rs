//! The shapes there are: the ones the engine has ready, the catalog of
//! more, as it's downloaded (the engine reads it, and says which shapes
//! there are to use), and the ones found in a file someone has.

use broidy_engine::shapes::catalog::{Catalog, Names};
use broidy_engine::raster::Raster;
use broidy_engine::shapes::{self, Group};
use std::collections::HashMap;

/// A group of the catalog's shapes: what it goes by, and what it's
/// called in each language (by language tag: `en`, `pt-BR`).
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct CatalogGroupRead {
    pub id: String,
    pub titles: HashMap<String, String>,
}

/// A shape of the catalog: what it goes by, its group, what it's called
/// in each language, and the way round it, kept as "x,y x,y" in
/// ten-thousandths of a box one unit a side about zero, y down.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct CatalogShapeRead {
    pub id: String,
    pub group: String,
    pub titles: HashMap<String, String>,
    pub outline: String,
}

/// The catalog: its groups and its shapes, in the order they're shown.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct ShapeCatalogRead {
    pub groups: Vec<CatalogGroupRead>,
    pub shapes: Vec<CatalogShapeRead>,
}

/// A shape the app has without downloading it, as the engine has it:
/// what it goes by, its group, what it's called in each language, the
/// way round it as x, y, x, y… in a box one unit a side about zero, y
/// down, and whether it's one of the usual ones, offered straight from
/// the tools.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct ReadyShapeRead {
    pub id: String,
    pub group: String,
    pub titles: HashMap<String, String>,
    pub outline: Vec<f64>,
    pub usual: bool,
}

/// The shapes the app has without downloading them, and their groups, in
/// the order they're shown.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct ReadyShapesRead {
    pub groups: Vec<CatalogGroupRead>,
    pub shapes: Vec<ReadyShapeRead>,
}

fn names(said: &Names) -> HashMap<String, String> {
    said.iter().map(|(tag, name)| (tag.clone(), name.clone())).collect()
}

/// Every shape the engine has ready, by its groups.
#[uniffi::export]
pub fn ready_shapes() -> ReadyShapesRead {
    let usual: Vec<String> = shapes::usual().into_iter().map(|shape| shape.id).collect();
    ReadyShapesRead {
        groups: (Group::ALL.iter())
            .map(|group| CatalogGroupRead { id: group.id().to_string(), titles: names(&group.titles()) })
            .collect(),
        shapes: (shapes::ready().into_iter())
            .map(|shape| ReadyShapeRead {
                usual: usual.contains(&shape.id),
                group: shape.group.id().to_string(),
                titles: names(&shape.titles),
                outline: shape.outline.iter().flat_map(|p| [p.x, p.y]).collect(),
                id: shape.id,
            })
            .collect(),
    }
}

/// The shapes in a file someone chose, as the engine finds them: a
/// drawing (SVG), or a picture (PNG, JPEG), where what's dark or colored
/// on white or on nothing is what's drawn. Each thing drawn apart from
/// the rest is a shape, the way round its outside as x, y, x, y… in a box
/// one unit a side about zero, y down; in reading order, at most
/// [`shapes::MOST`]. None, of what's neither, or has nothing drawn in it.
#[uniffi::export]
pub fn shapes_in_file(file: Vec<u8>) -> Vec<Vec<f64>> {
    // A drawing says so near its start.
    let start = String::from_utf8_lossy(&file[..file.len().min(2048)]);
    let found = if start.contains("<svg") || start.contains("<?xml") {
        shapes::in_drawing(&file, &crate::text::fonts())
    } else {
        Raster::decode(&file).map(|picture| shapes::in_picture(&picture)).unwrap_or_default()
    };
    found.into_iter().map(|outline| outline.iter().flat_map(|p| [p.x, p.y]).collect()).collect()
}

/// The catalog of shapes in `json` (its `index.json`), with only the
/// shapes there are to use: none, of what isn't a catalog. (An emblem,
/// a shape that's a line with circles and words within it, isn't one
/// the app adds yet: it's passed over, as the app from before the
/// catalog had any passes it over.)
#[uniffi::export]
pub fn shape_catalog(json: Vec<u8>) -> Option<ShapeCatalogRead> {
    let catalog = Catalog::read(&json).ok()?;
    Some(ShapeCatalogRead {
        groups: (catalog.groups.iter())
            .map(|group| CatalogGroupRead { id: group.id.clone(), titles: names(&group.title) })
            .collect(),
        shapes: (catalog.shapes.iter())
            .filter(|shape| shape.emblem.is_none())
            .map(|shape| CatalogShapeRead {
                id: shape.id.clone(),
                group: shape.group.clone(),
                titles: names(&shape.title),
                outline: shape.outline.clone(),
            })
            .collect(),
    })
}

/// What a name is in `language` (`pt-BR`), of what it's called in each:
/// in it, or the nearest there is (another of its kind, or English).
#[uniffi::export]
pub fn catalog_title(titles: HashMap<String, String>, language: String) -> String {
    let said: Names = titles.into_iter().collect();
    broidy_engine::shapes::catalog::said_in(&said, &language).to_string()
}
