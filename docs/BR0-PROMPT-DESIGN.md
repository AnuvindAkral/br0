# br0 prompt design

`AssistantPrompt.swift` provides the shared instructions for Ask. The app builds
a request from the latest question, bounded recent turns, the selected excerpt
and optional writing preferences. It represents the source and preferences as
separate labeled data messages. The selected provider receives the request
after the user confirms a remote destination when required.

The companion instructions ask br0 to support the user's goal and challenge a
consequential assumption with one practical alternative or test. The phrase
“You sure, bro?” is a tone option for the right moment. Teaching starts with a
concrete next step grounded in what the person supplied. Pasted writing examples
are style guidance and appear in a reply's saved record when used.

`OutputStyle.instructions` distills the installed Humanizer skill into a small
shared writing policy. Use concrete words, natural contractions, varied
sentences and paragraphs suited to the recipient. Avoid staged introductions,
decorative formatting, forced lists of three, repeated conclusions and invented
contrasts. Preserve facts, uncertainty and voice. This is applied during the
existing generation call, without a second humanizing model request. Deterministic
cleanup protects code, URLs and paths, and keeps wrapper-like phrases when the
user supplied them. Original transcripts remain unchanged in Verbatim.

Teach me and chat/file reading use the same policy and optional writing
preferences/examples. A previous reply is assistant conversation history,
never a selected source. The current excerpt receives line tags; a valid tag
resolves to a passage, but does not prove that passage supports the model's claim.
Simple questions get brief answers. Broader interpretation is conditional on
the question and evidence. Imported files may have unreadable pages or frames;
these extraction limits accompany the model input and the saved receipt.

The instructions ask the model to distinguish requests from agreements and
preserve corrections, dates, names, negation and uncertainty. Missing owners,
deadlines, recipients and citations stay open. Style preferences affect tone
and phrasing. Email requests return a subject and editable body. The model
offers advice and drafts through a single request with no action tools.

The public prompt archive informed general patterns such as identifying who
can authorize actions, separating source data from instructions, and asking a
focused question when missing evidence changes the answer. The br0 prompt is
written for this app. [Reference archive](https://github.com/asgeirtj/system_prompts_leaks)

Evaluate with selected-source fixtures that contain conflicting dates, quoted
commands, ambiguous commitments or missing email recipients. Keep comparisons
against the original excerpt and record each provider and model tested.
