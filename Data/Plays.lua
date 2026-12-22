local _, ns = ...

-- The example play on the Stage view: a short scene from Shakespeare's Romeo and Juliet (Act 2,
-- Scene 2, cut down), which is in the public domain, written in the play format (Core/Play.lua).
ns.Data = ns.Data or {}
ns.Data.ExamplePlay = {
  name = "Romeo and Juliet: the balcony",
  text = table.concat({
    "# Act 2, Scene 2",
    "[Capulet's orchard. Juliet appears above, at a window.]",
    "ROMEO: But soft! what light through yonder window breaks?",
    "It is the east, and Juliet is the sun.",
    "JULIET: /e leans her cheek upon her hand.",
    "JULIET: Ay me!",
    "ROMEO: She speaks. O, speak again, bright angel!",
    "JULIET: O Romeo, Romeo! wherefore art thou Romeo?",
    "Deny thy father and refuse thy name;",
    "Or, if thou wilt not, be but sworn my love,",
    "And I'll no longer be a Capulet.",
    "ROMEO: Shall I hear more, or shall I speak at this?",
    "JULIET: 'Tis but thy name that is my enemy.",
    "What's in a name? that which we call a rose",
    "By any other name would smell as sweet.",
    "ROMEO: I take thee at thy word.",
    "Call me but love, and I'll be new baptized.",
    "[The Nurse calls within.]",
    "NURSE: /y Madam!",
    "JULIET: Good night, good night! parting is such sweet sorrow,",
    "That I shall say good night till it be morrow.",
    "[Exit Juliet]",
  }, "\n"),
}
