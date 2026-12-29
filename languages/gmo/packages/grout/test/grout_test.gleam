import gleeunit
import gleeunit/should

import grout

pub fn main() {
  gleeunit.main()
}

pub fn package_name_test() {
  grout.package_name() |> should.equal("grout")
}
