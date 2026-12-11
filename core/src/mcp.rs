//! Broidy's MCP server, inside the app: an agent (on a computer, over
//! the network) works on the designs kept here.
//!
//! The server is the engine's own (`broidy-mcp`); the designs are the
//! app's. An agent's call is answered here, a message at a time
//! ([`McpServer::reply`]: how messages come and go is the app's to
//! see to). For a call about a design, the app is asked for the design
//! as it is ([`McpDesigns::read`]), the server does what's asked to a
//! design of the engine's made of it, and the app is handed what came
//! of that ([`McpDesigns::apply`]): each object either one of its own,
//! as it was, or a new one read from the engine's (as one read from a
//! drawing is). So what an agent doesn't touch stays exactly what it
//! was, with all the app knows of it.

use crate::export::{ExportObject, kept_object};
use crate::open::{OpenedObject, read};
use crate::text::fonts;
use broidy_engine::model::{Design, Hoop, Object, ObjectId};
use broidy_mcp::{Host, Listed, Session, protocol};
use serde_json::{Value, json};
use std::collections::HashMap;
use std::sync::{Arc, Mutex, MutexGuard};

/// A design there is, for an agent to say which.
#[derive(uniffi::Record, Clone, Debug)]
pub struct McpListed {
    /// What it goes by, for as long as it's there.
    pub id: String,
    pub name: String,
    /// It's the one in the editor.
    pub in_front: bool,
    pub objects: u32,
    /// Its hoop, mm.
    pub hoop_w: f64,
    pub hoop_h: f64,
}

/// An object of a design as the app has it: what it goes by there,
/// whether it's hidden or locked, and all there is to write of it.
#[derive(uniffi::Record, Clone, Debug)]
pub struct McpObject {
    pub id: String,
    pub hidden: bool,
    pub locked: bool,
    pub object: ExportObject,
}

/// A design as it is: every object in it, in the order they're sewn
/// (the hidden ones too), and a number that's another whenever the
/// design has changed.
#[derive(uniffi::Record, Clone, Debug)]
pub struct McpRead {
    pub name: String,
    pub hoop_w: f64,
    pub hoop_h: f64,
    pub revision: u64,
    pub objects: Vec<McpObject>,
}

/// An object of a design as an agent left it: one the app has (`kept`:
/// what it goes by there), as it was but for what's said here; or a new
/// one (`opened`), to be sewn as one read from a drawing is. A new text
/// is turned `turned` degrees about its middle, turned over first where
/// `mirrored`.
#[derive(uniffi::Record, Clone, Debug)]
pub struct McpPart {
    pub kept: Option<String>,
    pub opened: Option<OpenedObject>,
    pub name: String,
    pub hidden: bool,
    pub locked: bool,
    pub turned: f32,
    pub mirrored: bool,
}

/// What an agent made of a design: its hoop, and its objects in the
/// order they're sewn. It was made of the design as it was at
/// `revision`: of a design that's changed since, it isn't to be done.
#[derive(uniffi::Record, Clone, Debug)]
pub struct McpChange {
    pub revision: u64,
    pub hoop_w: f64,
    pub hoop_h: f64,
    pub parts: Vec<McpPart>,
}

/// The app's designs, as the server asks after them. (Asked from
/// whatever thread an agent's message is answered on.)
#[uniffi::export(callback_interface)]
pub trait McpDesigns: Send + Sync {
    /// The designs there are.
    fn listed(&self) -> Vec<McpListed>;
    /// A design's revision. None: there's no such design.
    fn revision(&self, design: String) -> Option<u64>;
    fn read(&self, design: String) -> Option<McpRead>;
    /// Has the design be what an agent made of it: one change, to undo.
    /// What each part goes by in the design now, in their order (empty,
    /// of one there was nothing to sew of). None: it wasn't done (the
    /// design is gone, or has changed since it was read).
    fn apply(&self, design: String, change: McpChange) -> Option<Vec<String>>;
    /// Starts a design: what it goes by.
    fn create(&self, name: String, hoop_w: f64, hoop_h: f64) -> Option<String>;
    /// Takes back the last change made to a design. False: there's none.
    fn undo(&self, design: String) -> bool;
}

/// An object of the app's as it was last read: what it goes by there,
/// and the engine's object made of it (none: there's nothing drawn of
/// it, and an agent isn't told of it).
struct Was {
    id: String,
    hidden: bool,
    locked: bool,
    made: Option<Object>,
}

/// What's known of a design between one call and the next.
#[derive(Default)]
struct Known {
    /// The number each of the app's objects goes by, for an agent: the
    /// same from one reading of the design to the next.
    numbers: HashMap<String, u64>,
    /// The highest number given.
    last: u64,
    /// The design as it was last read.
    revision: u64,
    read: Vec<Was>,
}

/// The app's designs, as the server has them.
struct Shelf {
    designs: Box<dyn McpDesigns>,
    known: Mutex<HashMap<String, Known>>,
}

/// A lock's hold, whatever became of whoever held it last.
fn held<T>(lock: &Mutex<T>) -> MutexGuard<'_, T> {
    lock.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// Which of the parts made so far a part is: of an object of the
/// engine's (by its number), or one of the app's that an agent isn't
/// told of (by where it was).
#[derive(Clone, Copy, PartialEq)]
enum Of {
    Number(u64),
    Untold(usize),
}

/// How far a text of the engine's is turned, degrees, and whether it's
/// turned over first.
fn turned(object: &Object) -> (f32, bool) {
    let Some(lettering) = &object.lettering else {
        return (0.0, false);
    };
    let put = lettering.placement;
    let over = put.a * put.d - put.b * put.c < 0.0;
    let angle = if over { (-put.b).atan2(-put.a) } else { put.b.atan2(put.a) };
    (angle.to_degrees() as f32, over)
}

impl Shelf {
    /// What an agent made of a design, as the app takes it: each object
    /// of the engine's that's as it was read is the app's own, kept;
    /// any other is read anew. The objects an agent isn't told of stay
    /// after what they came after.
    fn parts(known: &Known, design: &Design) -> Vec<(Of, McpPart)> {
        let was: HashMap<u64, &Was> =
            (known.read.iter()).filter_map(|was| was.made.as_ref().map(|made| (made.id.0, was))).collect();
        let kept = |was: &Was, name: &str, hidden: bool, locked: bool| McpPart {
            kept: Some(was.id.clone()),
            opened: None,
            name: name.to_string(),
            hidden,
            locked,
            turned: 0.0,
            mirrored: false,
        };
        let mut parts: Vec<(Of, McpPart)> = Vec::new();
        for object in &design.objects {
            let of = Of::Number(object.id.0);
            // (What it's called, and whether it's hidden or locked, are
            // the app's to set on its own object.)
            let same = |made: &Object| {
                let mut as_it_was = object.clone();
                as_it_was.name = made.name.clone();
                (as_it_was.hidden, as_it_was.locked) = (made.hidden, made.locked);
                as_it_was == *made
            };
            match was.get(&object.id.0) {
                Some(was) if was.made.as_ref().is_some_and(same) => {
                    parts.push((of, kept(was, &object.name, object.hidden, object.locked)));
                }
                _ => {
                    let mut opened = Vec::new();
                    read(object, &design.images, &mut opened);
                    let (turned, mirrored) = turned(object);
                    for opened in opened {
                        let text = opened.text.is_some();
                        parts.push((
                            of,
                            McpPart {
                                kept: None,
                                name: opened.name.clone(),
                                opened: Some(opened),
                                hidden: object.hidden,
                                locked: object.locked,
                                turned: if text { turned } else { 0.0 },
                                mirrored: text && mirrored,
                            },
                        ));
                    }
                }
            }
        }
        for (at, untold) in known.read.iter().enumerate().filter(|(_, was)| was.made.is_none()) {
            // After the nearest before it that's still there.
            let before = (0..at).rev().find_map(|before| {
                let of = match &known.read[before].made {
                    Some(made) => Of::Number(made.id.0),
                    None => Of::Untold(before),
                };
                parts.iter().rposition(|(part, _)| *part == of)
            });
            let part = kept(untold, "", untold.hidden, untold.locked);
            parts.insert(before.map_or(0, |before| before + 1), (Of::Untold(at), part));
        }
        parts
    }
}

impl Host for Shelf {
    fn designs(&self) -> Vec<Listed> {
        let listed = |design: McpListed| Listed {
            id: design.id,
            name: design.name,
            in_front: design.in_front,
            objects: design.objects as usize,
            hoop: (design.hoop_w, design.hoop_h),
        };
        self.designs.listed().into_iter().map(listed).collect()
    }

    fn revision(&self, id: &str) -> Option<u64> {
        self.designs.revision(id.to_string())
    }

    fn read(&self, id: &str) -> Result<(Design, u64), String> {
        let read = (self.designs.read(id.to_string()))
            .ok_or_else(|| format!("The design {id} isn't there any more. list_designs says which there are."))?;
        let mut all = held(&self.known);
        let known = all.entry(id.to_string()).or_default();
        let mut design = Design::new(read.name);
        design.hoop = Hoop::new(read.hoop_w.clamp(10.0, 2000.0), read.hoop_h.clamp(10.0, 2000.0));
        let mut numbers = HashMap::new();
        known.read.clear();
        for object in read.objects {
            let made = kept_object(&object.object, &mut design).map(|mut made| {
                let number = known.numbers.get(&object.id).copied().unwrap_or_else(|| {
                    known.last += 1;
                    known.last
                });
                numbers.insert(object.id.clone(), number);
                made.id = ObjectId(number);
                (made.hidden, made.locked) = (object.hidden, object.locked);
                made
            });
            if let Some(made) = &made {
                design.objects.push(made.clone());
            }
            known.read.push(Was { id: object.id, hidden: object.hidden, locked: object.locked, made });
        }
        // (The numbers of what's gone go with it, and aren't given again.)
        known.numbers = numbers;
        design.keep_ids_past(known.last);
        known.revision = read.revision;
        Ok((design, read.revision))
    }

    fn write(&self, id: &str, design: &Design) -> Result<(), String> {
        let mut all = held(&self.known);
        let known = all.get_mut(id).ok_or("The design hasn't been read yet.")?;
        let parts = Shelf::parts(known, design);
        let change = McpChange {
            revision: known.revision,
            hoop_w: design.hoop.width,
            hoop_h: design.hoop.height,
            parts: parts.iter().map(|(_, part)| part.clone()).collect(),
        };
        let now = (self.designs.apply(id.to_string(), change))
            .ok_or("The design was changed in the app just now, or is gone: look at it again, and try once more.")?;
        // The first object made of each of the engine's goes by its
        // number from now on (the others by new ones, when next read).
        let mut given: Vec<u64> = Vec::new();
        for ((of, part), id) in parts.iter().zip(&now) {
            if let (Of::Number(number), None, false) = (of, &part.kept, id.is_empty()) {
                if !given.contains(number) {
                    given.push(*number);
                    // (What went by it before is gone.)
                    known.numbers.retain(|_, taken| taken != number);
                    known.numbers.insert(id.clone(), *number);
                }
                known.last = known.last.max(*number);
            }
        }
        Ok(())
    }

    fn create(&self, design: &Design) -> Result<String, String> {
        (self.designs.create(design.name.clone(), design.hoop.width, design.hoop.height))
            .ok_or_else(|| "The design couldn't be started: a hoop here is 20 to 500 mm a side.".to_string())
    }

    fn undo(&self, id: &str) -> Result<(), String> {
        if self.designs.undo(id.to_string()) {
            Ok(())
        } else {
            Err("There's nothing to take back in that design.".into())
        }
    }
}

/// A tool an agent called: which, about which design (as the agent said
/// it), and whether it failed.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct McpCall {
    pub tool: String,
    pub design: Option<String>,
    pub failed: bool,
}

/// What's said back to a message, and what there is to tell of it: the
/// agent, where it says who it is ("claude-code 2.1"), and the tools it
/// called.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct McpReply {
    /// None: nothing is owed it (it told something, and asked nothing).
    pub body: Option<String>,
    pub client: Option<String>,
    pub calls: Vec<McpCall>,
}

/// A tool an agent is offered, for a person to read.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct McpTool {
    pub name: String,
    pub title: String,
    pub about: String,
}

/// The tools the server offers an agent.
#[uniffi::export]
pub fn mcp_tools() -> Vec<McpTool> {
    let told = |tool: broidy_mcp::Offered| McpTool {
        name: tool.name.to_string(),
        title: tool.title.to_string(),
        about: tool.description,
    };
    broidy_mcp::offered(true).into_iter().map(told).collect()
}

/// An agent a person can connect, and what they do on the computer it's
/// on for it to find the server here.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct McpAgent {
    /// What it goes by in a setting: "claude", "codex", "antigravity".
    pub key: String,
    pub name: String,
    pub maker: String,
    /// The command it's started with in a terminal.
    pub program: String,
    pub steps: Vec<McpStep>,
}

/// One thing to do: a command to run in a terminal, or (with `file`) an
/// entry to have in that file of the agent's settings.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct McpStep {
    pub file: Option<String>,
    pub text: String,
}

/// The agents there are, and how each is connected to the server at
/// `address`.
#[uniffi::export]
pub fn mcp_agents(address: String) -> Vec<McpAgent> {
    use broidy_mcp::connect::{Agent, Reached, Step, steps};
    let told = |step: Step| match step {
        Step::Run(text) => McpStep { file: None, text },
        Step::Write { file, text } => McpStep { file: Some(file.to_string()), text },
    };
    let agent = |agent: Agent| McpAgent {
        key: agent.key().to_string(),
        name: agent.name().to_string(),
        maker: agent.maker().to_string(),
        program: agent.program().to_string(),
        steps: steps(agent, Reached::At(&address)).into_iter().map(told).collect(),
    };
    Agent::ALL.into_iter().map(agent).collect()
}

/// The server: it answers an agent's messages about the app's designs.
#[derive(uniffi::Object)]
pub struct McpServer {
    session: Mutex<Session>,
}

/// Who an agent says it is, where a message says.
fn client(message: &Value) -> Option<String> {
    let params = message.get("params")?;
    let info = (params.get("clientInfo"))
        .or_else(|| params.get("_meta")?.get("io.modelcontextprotocol/clientInfo"))?;
    let name = info.get("name")?.as_str()?.trim();
    let version = info.get("version").and_then(Value::as_str).unwrap_or("").trim();
    (!name.is_empty()).then(|| format!("{name} {version}").trim().to_string())
}

#[uniffi::export]
impl McpServer {
    /// A server for these designs. `lines` are the fonts drawn in single
    /// lines, among those there are to set words in.
    #[uniffi::constructor]
    pub fn new(designs: Box<dyn McpDesigns>, lines: Vec<String>) -> Arc<McpServer> {
        let shelf = Shelf { designs, known: Mutex::new(HashMap::new()) };
        Arc::new(McpServer { session: Mutex::new(Session::hosted(Box::new(shelf), fonts(), &lines)) })
    }

    /// Answers a message (or several at once, in a list), as JSON.
    pub fn reply(&self, message: String) -> McpReply {
        let mut session = held(&self.session);
        // (Whatever goes wrong in there, the app goes on.)
        let answered = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| protocol::reply(&message, &mut session)));
        let answer = answered.unwrap_or_else(|_| {
            let id = serde_json::from_str::<Value>(&message).ok().and_then(|asked| asked.get("id").cloned());
            Some(json!({
                "jsonrpc": "2.0",
                "id": id,
                "error": {"code": -32603, "message": "Internal error: that couldn't be done."},
            }))
        });
        let asked = serde_json::from_str::<Value>(&message).unwrap_or(Value::Null);
        let asked: Vec<&Value> = asked.as_array().map_or_else(|| vec![&asked], |several| several.iter().collect());
        let answers: Vec<&Value> = match &answer {
            Some(Value::Array(several)) => several.iter().collect(),
            Some(one) => vec![one],
            None => Vec::new(),
        };
        let mut calls = Vec::new();
        for message in asked.iter().filter(|message| message["method"] == "tools/call") {
            let Some(tool) = message["params"]["name"].as_str() else { continue };
            let answer = answers.iter().find(|answer| message.get("id").is_some() && answer.get("id") == message.get("id"));
            let failed = answer.is_none_or(|answer| answer.get("error").is_some() || answer["result"]["isError"] == true);
            let design = message["params"]["arguments"]["design"].as_str().map(str::to_string);
            calls.push(McpCall { tool: tool.to_string(), design, failed });
        }
        McpReply {
            body: answer.map(|answer| answer.to_string()),
            client: asked.iter().find_map(|message| client(message)),
            calls,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Sewn, use_text_fonts};

    /// A design as an app keeps one: its objects, and how it was before
    /// each change.
    struct Kept {
        id: String,
        name: String,
        hoop: (f64, f64),
        revision: u64,
        objects: Vec<McpObject>,
        before: Vec<Vec<McpObject>>,
    }

    #[derive(Default)]
    struct Designs {
        kept: Vec<Kept>,
        made: u32,
    }

    /// An app, as far as the server knows one.
    #[derive(Clone, Default)]
    struct App(Arc<Mutex<Designs>>);

    /// A stroke as the app keeps one: its points, pressed evenly.
    fn stroke(line: &[u8]) -> Vec<u8> {
        let mut samples = Vec::new();
        for place in line.chunks_exact(8) {
            samples.extend_from_slice(place);
            samples.extend_from_slice(&1.0f32.to_le_bytes());
            samples.extend_from_slice(&1.0f32.to_le_bytes());
        }
        samples
    }

    impl App {
        fn design(&self, id: &str) -> Vec<McpObject> {
            let designs = held(&self.0);
            designs.kept.iter().find(|kept| kept.id == id).expect("the design").objects.clone()
        }

        /// What the app does itself, between an agent's calls.
        fn edit(&self, id: &str, edit: impl FnOnce(&mut Vec<McpObject>)) {
            let mut designs = held(&self.0);
            let kept = designs.kept.iter_mut().find(|kept| kept.id == id).expect("the design");
            kept.before.push(kept.objects.clone());
            edit(&mut kept.objects);
            kept.revision += 1;
        }
    }

    impl McpDesigns for App {
        fn listed(&self) -> Vec<McpListed> {
            let designs = held(&self.0);
            let listed = |kept: &Kept| McpListed {
                id: kept.id.clone(),
                name: kept.name.clone(),
                in_front: false,
                objects: kept.objects.len() as u32,
                hoop_w: kept.hoop.0,
                hoop_h: kept.hoop.1,
            };
            designs.kept.iter().map(listed).collect()
        }

        fn revision(&self, design: String) -> Option<u64> {
            held(&self.0).kept.iter().find(|kept| kept.id == design).map(|kept| kept.revision)
        }

        fn read(&self, design: String) -> Option<McpRead> {
            let designs = held(&self.0);
            let kept = designs.kept.iter().find(|kept| kept.id == design)?;
            Some(McpRead {
                name: kept.name.clone(),
                hoop_w: kept.hoop.0,
                hoop_h: kept.hoop.1,
                revision: kept.revision,
                objects: kept.objects.clone(),
            })
        }

        fn apply(&self, design: String, change: McpChange) -> Option<Vec<String>> {
            let mut designs = held(&self.0);
            let mut made = designs.made;
            let kept = designs.kept.iter_mut().find(|kept| kept.id == design)?;
            if kept.revision != change.revision {
                return None;
            }
            let mut objects = Vec::new();
            for part in change.parts {
                let object = match (&part.kept, part.opened) {
                    (Some(id), _) => {
                        let mut object = kept.objects.iter().find(|object| object.id == *id)?.clone();
                        if !part.name.is_empty() {
                            object.object.name = part.name;
                        }
                        (object.hidden, object.locked) = (part.hidden, part.locked);
                        object
                    }
                    (None, Some(opened)) => {
                        made += 1;
                        McpObject {
                            id: format!("o{made}"),
                            hidden: part.hidden,
                            locked: part.locked,
                            object: ExportObject {
                                name: opened.name,
                                thread: opened.thread,
                                settings: opened.settings,
                                samples: stroke(&opened.line),
                                exact: true,
                                holes: opened.holes,
                                column: opened.column,
                                text: opened.text,
                                x: opened.x,
                                y: opened.y,
                                turned: part.turned,
                                mirrored: part.mirrored,
                                photo: opened.photo,
                                sewn: Sewn { points: Vec::new(), pieces: Vec::new() },
                                after: opened.after,
                            },
                        }
                    }
                    (None, None) => return None,
                };
                objects.push(object);
            }
            let now = objects.iter().map(|object| object.id.clone()).collect();
            kept.before.push(std::mem::replace(&mut kept.objects, objects));
            kept.hoop = (change.hoop_w, change.hoop_h);
            kept.revision += 1;
            designs.made = made;
            Some(now)
        }

        fn create(&self, name: String, hoop_w: f64, hoop_h: f64) -> Option<String> {
            let mut designs = held(&self.0);
            let id = format!("d{}", designs.kept.len() + 1);
            designs.kept.push(Kept { id: id.clone(), name, hoop: (hoop_w, hoop_h), revision: 1, objects: Vec::new(), before: Vec::new() });
            Some(id)
        }

        fn undo(&self, design: String) -> bool {
            let mut designs = held(&self.0);
            let Some(kept) = designs.kept.iter_mut().find(|kept| kept.id == design) else {
                return false;
            };
            let Some(before) = kept.before.pop() else { return false };
            kept.objects = before;
            kept.revision += 1;
            true
        }
    }

    /// An agent's call of a tool, and what's said back: the answer read
    /// as JSON, or why it failed.
    fn call(server: &McpServer, tool: &str, arguments: Value) -> Result<Value, String> {
        let message = json!({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": tool, "arguments": arguments}});
        let reply = server.reply(message.to_string());
        let answer: Value = serde_json::from_str(&reply.body.expect("an answer")).expect("JSON");
        let result = &answer["result"];
        let blocks = result["content"].as_array().unwrap_or_else(|| panic!("{tool}: {answer}"));
        let text = (blocks.iter().find(|block| block["type"] == "text")).and_then(|block| block["text"].as_str());
        let text = text.expect("something said");
        let failed = result["isError"] == true;
        assert_eq!(reply.calls, [McpCall { tool: tool.to_string(), design: arguments["design"].as_str().map(str::to_string), failed }]);
        if failed { Err(text.to_string()) } else { Ok(serde_json::from_str(text).expect("said as JSON")) }
    }

    fn said(server: &McpServer, tool: &str, arguments: Value) -> Value {
        call(server, tool, arguments).unwrap_or_else(|why| panic!("{tool}: {why}"))
    }

    #[test]
    fn an_agent_works_on_the_apps_designs_and_what_it_leaves_alone_stays_the_apps() {
        use_text_fonts(concat!(env!("CARGO_MANIFEST_DIR"), "/../Broidy/Fonts").to_string());
        let app = App::default();
        let server = McpServer::new(Box::new(app.clone()), vec!["Hershey Sans".to_string()]);

        // Who it is, and what it's offered: nothing about files.
        let hello = json!({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
            "protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "claude-code", "version": "2.1"}}});
        let reply = server.reply(hello.to_string());
        assert_eq!(reply.client.as_deref(), Some("claude-code 2.1"));
        assert!(reply.calls.is_empty() && reply.body.is_some_and(|body| body.contains("list_designs")));
        let told = json!({"jsonrpc": "2.0", "method": "notifications/initialized"});
        assert_eq!(server.reply(told.to_string()), McpReply { body: None, client: None, calls: Vec::new() });
        let tools = mcp_tools();
        assert!(tools.iter().any(|tool| tool.name == "add_text" && !tool.title.is_empty() && !tool.about.is_empty()));
        assert!(!tools.iter().any(|tool| tool.name == "export"));
        let fonts = said(&server, "list_fonts", json!({}));
        assert!(fonts["broidy"].as_array().is_some_and(|fonts| fonts.contains(&json!("Oswald"))), "{fonts}");
        assert_eq!(fonts["single_line"], json!(["Hershey Sans"]));

        // A design started, and drawn in: the app has each object, sewn
        // its own way.
        let started = said(&server, "new_design", json!({"name": "Rose", "hoop": {"width": 130, "height": 180}}));
        assert_eq!(started["design"], "d1");
        let circle = json!({"kind": "circle", "radius": 10, "center": [-20, 0]});
        let fill = said(&server, "add_shape", json!({"design": "Rose", "shape": circle, "stitch": {"kind": "fill"}, "thread": "#c8102e", "name": "disc"}));
        let line = json!({"kind": "line", "from": [0, -20], "to": [30, -20]});
        let run = said(&server, "add_shape", json!({"design": "Rose", "shape": line, "stitch": {"kind": "run"}, "thread": "#1a1a1a"}));
        let text = said(&server, "add_text", json!({"design": "Rose", "text": "Rosa", "size": 8, "thread": "#0a3d91", "at": [10, 20], "angle": 30}));
        let number = |said: &Value| said["objects"][0]["id"].as_u64().expect("its number");
        let (fill, run, text) = (number(&fill), number(&run), number(&text));
        let objects = app.design("d1");
        assert_eq!(objects.len(), 3);
        assert_eq!(objects[0].object.name, "disc");
        assert_eq!(objects[0].object.thread, 0xc8102e);
        assert_eq!(objects[0].object.settings.kind, crate::StitchKind::Fill);
        assert_eq!(objects[1].object.settings.kind, crate::StitchKind::Running);
        // (A text is a text still, turned as it was asked to be.)
        assert_eq!(objects[2].object.text.as_ref().map(|text| text.text.as_str()), Some("Rosa"));
        assert!((objects[2].object.turned - 30.0).abs() < 0.01, "turned {}", objects[2].object.turned);
        let seen = said(&server, "get_design", json!({"design": "d1"}));
        let numbers: Vec<u64> = seen["objects"].as_array().expect("objects").iter().map(|o| o["id"].as_u64().expect("id")).collect();
        assert_eq!(numbers, [fill, run, text]);
        assert_eq!(seen["objects"][2]["text"]["text"], "Rosa");
        assert!(seen["stitches"].as_u64().expect("stitches") > 200);

        // One of them moved: that one is made anew, and goes by the
        // number it had; the others are the app's own, as they were.
        let ids = |objects: &[McpObject]| objects.iter().map(|object| object.id.clone()).collect::<Vec<_>>();
        let before = ids(&objects);
        let moved = said(&server, "transform_objects", json!({"design": "d1", "ids": [run], "move": [0, 5]}));
        assert_eq!(moved["objects"][0]["id"], run);
        assert_eq!(moved["objects"][0]["bounds"][1], -15.0);
        let after = ids(&app.design("d1"));
        assert_eq!((&after[0], &after[2]), (&before[0], &before[2]));
        assert_ne!(after[1], before[1]);

        // Hidden and called something else, an object is the app's own
        // still.
        let hidden = said(&server, "update_object", json!({"design": "d1", "id": fill, "hidden": true, "name": "sun"}));
        assert_eq!(hidden["objects"][0]["hidden"], true);
        let objects = app.design("d1");
        assert_eq!(ids(&objects), after);
        assert!(objects[0].hidden && objects[0].object.name == "sun");

        // What the app has that an agent isn't told of (nothing drawn of
        // it) stays where it was, whatever is done round it.
        app.edit("d1", |objects| {
            let mut untold = objects[0].clone();
            untold.id = "untold".to_string();
            untold.object.samples.clear();
            objects.insert(1, untold);
        });
        let seen = said(&server, "get_design", json!({"design": "d1"}));
        assert_eq!(seen["objects"].as_array().map(Vec::len), Some(3));
        said(&server, "reorder_objects", json!({"design": "d1", "id": text, "to": 0}));
        let objects = app.design("d1");
        assert_eq!(ids(&objects), [after[2].as_str(), after[0].as_str(), "untold", after[1].as_str()]);

        // What the app takes out is gone for the agent, and nothing
        // else's number changes; an object added goes by a new one.
        app.edit("d1", |objects| objects.retain(|object| object.id != after[1]));
        let seen = said(&server, "get_design", json!({"design": "d1"}));
        let numbers: Vec<u64> = seen["objects"].as_array().expect("objects").iter().map(|o| o["id"].as_u64().expect("id")).collect();
        assert_eq!(numbers, [text, fill]);
        let again = said(&server, "add_shape", json!({"design": "d1", "shape": {"kind": "rect", "width": 8, "height": 8}, "stitch": {"kind": "fill"}, "thread": "#444444"}));
        assert!(number(&again) > text.max(fill).max(run));

        // Taken back, there: the app's last change, whoever made it.
        said(&server, "undo", json!({"design": "d1"}));
        assert_eq!(app.design("d1").len(), 3);
        assert!(call(&server, "get_design", json!({"design": "Lily"})).is_err());
        assert!(call(&server, "preview", json!({"design": "d1", "pixels": 256})).is_ok());
    }

    #[test]
    fn an_agent_makes_shapes_of_shapes_in_the_apps_designs() {
        use_text_fonts(concat!(env!("CARGO_MANIFEST_DIR"), "/../Broidy/Fonts").to_string());
        let app = App::default();
        let server = McpServer::new(Box::new(app.clone()), vec!["Hershey Sans".to_string()]);
        // What needs no more of a design than its objects is offered
        // here; what needs its cloth, a machine, a picture laid to draw
        // over or a file isn't.
        let tools = mcp_tools();
        assert_eq!(tools.len(), 46);
        for there in ["combine_shapes", "cut_objects", "build_shape", "get_stitches", "erase", "snip", "measure"] {
            assert!(tools.iter().any(|tool| tool.name == there), "{there}");
        }
        for gone in ["export", "redo", "list_machines", "new_swatch", "trace_reference", "set_stitches", "save_design", "add_layer"] {
            assert!(!tools.iter().any(|tool| tool.name == gone), "{gone}");
        }

        said(&server, "new_design", json!({"name": "Shapes", "hoop": {"width": 130, "height": 180}}));
        let add = |shape: Value, kind: &str| {
            let added = said(&server, "add_shape", json!({"design": "d1", "shape": shape, "stitch": {"kind": kind}, "thread": "#c8102e"}));
            added["objects"][0]["id"].as_u64().expect("its number")
        };
        let kinds = || app.design("d1").iter().map(|object| object.object.settings.kind).collect::<Vec<_>>();
        let rows = |said: &Value| said["objects"].as_array().expect("objects").clone();
        let number = |row: &Value| row["id"].as_u64().expect("its number");
        let wide = |row: &Value| row["bounds"][2].as_f64().expect("a bound") - row["bounds"][0].as_f64().expect("a bound");

        // Two discs made one shape: the app has the one, a fill still,
        // and it's read again as it was left.
        let back = add(json!({"kind": "circle", "radius": 10, "center": [0, 0]}), "fill");
        let front = add(json!({"kind": "circle", "radius": 10, "center": [10, 0]}), "fill");
        let one = said(&server, "combine_shapes", json!({"design": "d1", "ids": [back, front], "how": "unite"}));
        let whole = number(&rows(&one)[0]);
        assert_eq!(kinds(), [crate::StitchKind::Fill]);
        let seen = said(&server, "get_design", json!({"design": "d1"}));
        assert_eq!(rows(&seen).len(), 1);
        assert_eq!(number(&rows(&seen)[0]), whole);
        assert!((wide(&rows(&seen)[0]) - 30.0).abs() < 0.5, "{seen}");

        // Cut with the knife, it's two; one of them given a border and
        // a copy bigger all round.
        let halves = said(&server, "cut_objects", json!({"design": "d1", "along": [[5, -20], [5, 20]]}));
        assert_eq!(rows(&halves).len(), 2, "{halves}");
        assert_eq!(app.design("d1").len(), 2);
        let half = number(&rows(&halves)[0]);
        let border = said(&server, "add_border", json!({"design": "d1", "ids": [half]}));
        // (The app has a border; an agent is told of one as the needle
        // points it's sewn by, as of any border here.)
        assert_eq!(rows(&border).len(), 1, "{border}");
        assert!(kinds().contains(&crate::StitchKind::Border), "{:?}", kinds());
        let bigger = said(&server, "offset_objects", json!({"design": "d1", "ids": [half], "by": 2}));
        assert_eq!(rows(&bigger).len(), 1, "{bigger}");
        assert_eq!(app.design("d1").len(), 4);

        // A line: its stitches read, and what the thread does after it.
        // The app has it with a jump after.
        let line = add(json!({"kind": "line", "from": [-30, 40], "to": [-10, 40]}), "run");
        let read = said(&server, "get_stitches", json!({"design": "d1", "id": line}));
        assert_eq!(read["by_hand"], false);
        assert!(read["stitches"].as_u64().expect("stitches") >= 2, "{read}");
        let read = said(&server, "get_stitches", json!({"design": "d1", "id": line, "run": 0}));
        // (From whichever end the needle comes to it.)
        assert_eq!(read["points"][0][1], 40.0, "{read}");
        said(&server, "set_after", json!({"design": "d1", "id": line, "after": "jump"}));
        let kept = app.design("d1");
        let sewn = kept.last().expect("the line");
        assert_eq!((sewn.object.settings.kind, sewn.object.after), (crate::StitchKind::Running, crate::AfterSewn::Jump));

        // Words made shapes are shapes in the app; the eraser and the
        // scissors leave it the pieces; copies in a row are its objects.
        let words = said(&server, "add_text", json!({"design": "d1", "text": "Oi", "size": 10, "thread": "#0a3d91", "at": [0, -40]}));
        let words = number(&rows(&words)[0]);
        // (Their case set first: words still, in the app.)
        let upper = said(&server, "adjust_text", json!({"design": "d1", "id": words, "case": "upper"}));
        assert_eq!(rows(&upper)[0]["text"]["text"], "OI");
        assert!(app.design("d1").iter().any(|object| object.object.text.as_ref().is_some_and(|text| text.text == "OI")));
        let shapes = said(&server, "text_to_shapes", json!({"design": "d1", "ids": [words]}));
        assert!(rows(&shapes)[0].get("text").is_none(), "{shapes}");
        assert!(app.design("d1").iter().all(|object| object.object.text.is_none()));
        let bar = add(json!({"kind": "line", "from": [-30, 60], "to": [30, 60]}), "run");
        let rubbed = said(&server, "erase", json!({"design": "d1", "ids": [bar], "along": [[0, 55], [0, 65]], "size": 4}));
        assert_eq!(rows(&rubbed).len(), 2, "{rubbed}");
        let had = app.design("d1").len();
        let cut = said(&server, "snip", json!({"design": "d1", "at": [-16, 60.2]}));
        assert_eq!(rows(&cut).len(), 2, "{cut}");
        assert_eq!(app.design("d1").len(), had + 1);
        let dot = add(json!({"kind": "circle", "radius": 2, "center": [-40, -70]}), "fill");
        let had = app.design("d1").len();
        let row = said(&server, "repeat_objects", json!({"design": "d1", "ids": [dot], "copies": 3, "move": [10, 0]}));
        assert_eq!(rows(&row).len(), 3);
        assert_eq!(app.design("d1").len(), had + 3);

        // A fill's rows aimed, and a measure taken.
        let square = add(json!({"kind": "rect", "width": 20, "height": 20, "center": [40, 60]}), "fill");
        said(&server, "aim_fill", json!({"design": "d1", "ids": [square], "angle": 30}));
        let aimed = app.design("d1");
        let fill = aimed.last().expect("the square");
        assert!(fill.object.settings.angle.is_some_and(|angle| (angle - 30.0).abs() < 0.01), "{:?}", fill.object.settings.angle);
        let measured = said(&server, "measure", json!({"design": "d1", "from": [0, 0], "to": [30, 40]}));
        assert_eq!(measured["distance"], 50.0);
        // A drawing used as a fill's motif: the app has a motif fill.
        let zig = add(json!({"kind": "polygon", "points": [[50, 30], [52, 27], [54, 30]], "closed": false}), "run");
        let motif = said(&server, "use_as_motif", json!({"design": "d1", "ids": [square, zig]}));
        assert_eq!(rows(&motif)[0]["kind"], "motif", "{motif}");
        assert!(kinds().contains(&crate::StitchKind::Motif), "{:?}", kinds());
        // And all of it fitted in the hoop, each object the app's.
        let had = app.design("d1").len();
        said(&server, "fit_in_hoop", json!({"design": "d1"}));
        assert_eq!(app.design("d1").len(), had);

        // And each of those was one change of the app's, to take back:
        // the fitting, then the motif, whose drawing is there again.
        said(&server, "undo", json!({"design": "d1"}));
        said(&server, "undo", json!({"design": "d1"}));
        assert_eq!(app.design("d1").len(), had + 1);
        assert!(!kinds().contains(&crate::StitchKind::Motif), "{:?}", kinds());
    }

    #[test]
    fn the_three_agents_are_each_told_of_the_server_their_own_way() {
        let agents = mcp_agents("http://10.0.0.5:7265/mcp/abcd2345".into());
        let names: Vec<&str> = agents.iter().map(|agent| agent.name.as_str()).collect();
        assert_eq!(names, ["Claude Code", "Codex", "Antigravity"]);
        assert_eq!(agents[0].steps[0].file, None);
        assert_eq!(agents[0].steps[0].text, "claude mcp add --transport http broidy http://10.0.0.5:7265/mcp/abcd2345");
        assert_eq!(agents[1].steps[0].text, "codex mcp add broidy --url http://10.0.0.5:7265/mcp/abcd2345");
        assert_eq!(agents[2].steps[0].file.as_deref(), Some("~/.gemini/config/mcp_config.json"));
        assert!(agents[2].steps[0].text.contains("\"serverUrl\": \"http://10.0.0.5:7265/mcp/abcd2345\""));
    }
}
