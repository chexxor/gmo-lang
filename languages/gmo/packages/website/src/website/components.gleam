import lustre/attribute as a
import lustre/element
import lustre/element/html as h
import website/components/icons

const secondary_button_classes =
  "p-1 text-gray-700 hover:bg-gray-100 rounded-lg font-bold whitespace-nowrap"

fn header_link(target, text) {
  h.a([a.class(secondary_button_classes), a.href(target)], [element.text(text)])
}

fn header_icon_link(target, label, icon) {
  h.a(
    [
      a.class(
        secondary_button_classes
        <> " inline-flex items-center justify-center w-10 h-10",
      ),
      a.href(target),
      a.attribute("aria-label", label),
      a.title(label),
    ],
    [icon],
  )
}

pub fn header() {
  // z index needed to go over vimeo video embeds
  h.div(
    [
      a.class("bg-white bg-opacity-80 border-b border-white"),
      a.styles([#("backdrop-filter", "blur(6px)")]),
    ],
    [
      h.header([a.class("site-header mx-auto w-full max-w-7xl py-1")], [
        h.a([a.class("font-bold text-4xl"), a.href("/")], [element.text("EYG")]),
        h.div([a.class("site-nav")], [
          // header_link("/editor", "Editor"),
          header_link("/docs", "Docs"),
          header_link("/roadmap", "Roadmap"),
          header_link("/news", "News"),
        ]),
        h.div([a.class("site-social flex items-center gap-1")], [
          header_icon_link(
            "https://github.com/crowdhailer/eyg-lang",
            "EYG source on GitHub",
            icons.github(),
          ),
          header_icon_link(
            "https://discord.gg/RMYjPRgGXE",
            "Join the EYG Discord",
            icons.discord(),
          ),
        ]),
        // TODO reinstate when something worthwhile happens
      // case session {
      //   None ->
      //     h.div([a.class("flex px-2 gap-2")], [
      //       header_button(authenticate(auth_panel.UserClickedSignIn), "Sign in"),
      //       action_button(
      //         authenticate(auth_panel.UserClickedCreateAccount),
      //         "Get Started",
      //       ),
      //     ])
      //   Some(#(_session, user)) -> {
      //     let auth.User(email:, ..) = user
      //     h.div([a.class("flex gap-2"), a.style([#("align-items", "center")])], [
      //       h.span([], [element.text(email)]),
      //       action_button(
      //         authenticate(auth_panel.UserClickedSignOut),
      //         "Sign out",
      //       ),
      //     ])
      //   }
      // },
      ]),
    ],
  )
}

pub const signup = "mailing-signup"

pub fn footer() {
  h.div([a.class("bg-green-100")], [
    h.div([a.class("mx-auto max-w-3xl px-4 py-4 text-sm text-gray-600")], [
      element.text("EYG — Eat Your Greens. One IR, many languages and hosts."),
    ]),
  ])
}

pub fn signup_inline() {
  h.div([a.class("signup-grid max-w-3xl mx-auto")], [
    h.div([a.class("font-bold")], [
      element.text("Want to stay up to date?"),
      h.br([]),
      element.text("Join our mailing list."),
    ]),
    // The EO Campaign embed looks up its own <script data-form> tag and
    // removes it after inserting the form. Declaring it in the vdom races
    // re-renders (e.g. the clock): a replacement node can be detached before
    // the async fetch completes, and the embed then throws on a null
    // parentNode. Inject it imperatively instead, guarded so re-renders
    // never insert a second copy.
    h.script([], signup_loader),
  ])
}

// Injects the EO Campaign embed once the page has settled. The embed
// looks up its own <script data-form> tag and throws on a null parentNode
// if that tag is detached before its async fetch completes, which happens
// whenever a re-render replaces the footer subtree during initial load.
// Waiting for window load keeps the host attached for the fetch, and the
// readyState check re-arms the injection after any later re-render.
const signup_loader =
  "(function(){var id='b3a478b8-39e2-11ef-97b9-955caf3f5f36';"
  <> "function inject(){if(document.querySelector('script[data-form=\"'+id+'\"]')"
  <> "||document.querySelector('[data-form=\"'+id+'\"]'))return;"
  <> "var host=document.querySelector('.signup-grid');if(!host)return;"
  <> "var s=document.createElement('script');s.setAttribute('data-form',id);"
  <> "s.async=true;s.src='https://eocampaign1.com/form/'+id+'.js';"
  <> "host.appendChild(s);}"
  <> "if(document.readyState==='complete')inject();"
  <> "else window.addEventListener('load',inject,{once:true});})();"

pub fn card(children) {
  h.div(
    [
      a.class(
        "border border-white bg-gray-100 rounded-lg overflow-hidden shadow-xl",
      ),
    ],
    children,
  )
}

pub fn keycap(letter) {
  h.span(
    [
      a.styles([
        #("box-shadow", "1px 1px 0px 2px black"),
        #("font-size", "85%"),
        #("font-weight", "bold"),
        #("border-radius", "3px"),
        #("margin", "0 5px"),
        #("width", "19px"),
        #("display", "inline-block"),
        #("text-align", "center"),
      ]),
    ],
    [element.text(letter)],
  )
}

pub fn vimeo_intro() {
  [
    // h.div([a.attribute("style", "padding:75% 0 0 0;position:relative;")], [
  //   h.iframe([
  //     a.attribute("title", "New Recording - 10/13/2024, 8:14:28 PM"),
  //     a.attribute(
  //       "style",
  //       "position:absolute;top:0;left:0;width:100%;height:100%;",
  //     ),
  //     a.attribute(
  //       "allow",
  //       "autoplay; fullscreen; picture-in-picture; clipboard-write",
  //     ),
  //     a.attribute("frameborder", "0"),
  //     a.src(
  //       "https://player.vimeo.com/video/1019199789?h=3ee4fc598d&badge=0&autopause=0&player_id=0&app_id=58479",
  //     ),
  //   ]),
  // ]),
  // h.script([a.src("https://player.vimeo.com/api/player.js")], ""),
  ]
}
